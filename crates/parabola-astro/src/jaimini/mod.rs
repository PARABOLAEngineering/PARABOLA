//! Jaimini Sutras Independent Subsystem (JUS Ch. 1-2, BPHS Ch. 29-33 & 46).
//!
//! Strictly isolated from Parashari rules (`src/vedic/`) and Western dignities
//! (`src/analysis::traditional_dignity`): Whole-Sign Rashis only, 9 Navagrahas only,
//! Rashi Drishti bitmasks only, and Nakshatra birth-balance-free Rashi Dashas.

pub mod arudha;
pub mod dasha;
pub mod karakas;

use laminar_one::geom::mod_360;
use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;

pub use arudha::{
    ArgalaEntry, ArgalaResolution, ArgalaTieResolution, ArudhaConfig, ArudhaExceptionRule,
    ArudhaReport, KetuReversalScope, RASHI_DRISHTI_MASK, compute_arudhas_and_argala,
    rashi_drishti_signs,
};
pub use dasha::{
    JaiminiDashaConfig, JaiminiDashaKind, JaiminiDashaPeriod, JaiminiDashaResult,
    JaiminiDashaSchool, compute_jaimini_dasha, is_odd_footed,
};
pub use karakas::{
    CharaKarakaConfig, CharaKarakaEntry, CharaKarakaProfile, CoLordSelection, JaiminiDignityTier,
    KarakamsaSvamsaReport, RahuKetuExaltRule, SthiraKarakaEntry, TieGranularity,
    compute_chara_karakas, compare_rashi_bala, select_swami_bala, BhavaKarakaEntry,
    NaisargikaKarakaEntry, bhava_karakas, naisargika_karakas, BHAVA_KARAKAS, NAISARGIKA_KARAKAS,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[repr(u8)]
pub enum Navagraha {
    Sun = 0,
    Moon = 1,
    Mars = 2,
    Mercury = 3,
    Jupiter = 4,
    Venus = 5,
    Saturn = 6,
    Rahu = 7,
    Ketu = 8,
}

impl Navagraha {
    pub const ALL: [Self; 9] = [
        Self::Sun, Self::Moon, Self::Mars, Self::Mercury, Self::Jupiter,
        Self::Venus, Self::Saturn, Self::Rahu, Self::Ketu,
    ];
    pub const SEVEN: [Self; 7] = [
        Self::Sun, Self::Moon, Self::Mars, Self::Mercury, Self::Jupiter, Self::Venus, Self::Saturn,
    ];

    #[inline]
    pub const fn idx(self) -> usize {
        self as usize
    }

    pub const fn name(self) -> &'static str {
        match self {
            Self::Sun => "Sun",
            Self::Moon => "Moon",
            Self::Mars => "Mars",
            Self::Mercury => "Mercury",
            Self::Jupiter => "Jupiter",
            Self::Venus => "Venus",
            Self::Saturn => "Saturn",
            Self::Rahu => "Rahu",
            Self::Ketu => "Ketu",
        }
    }

    pub const fn naisargika_tie_rank(self) -> u8 {
        self as u8
    }

    pub const fn is_natural_benefic(self) -> bool {
        matches!(self, Self::Moon | Self::Mercury | Self::Jupiter | Self::Venus)
    }

    pub const fn exalt_sign(self, rule: RahuKetuExaltRule) -> usize {
        match (self, rule) {
            (Self::Sun, _) => 0,
            (Self::Moon, _) => 1,
            (Self::Mars, _) => 9,
            (Self::Mercury, _) => 5,
            (Self::Jupiter, _) => 3,
            (Self::Venus, _) => 11,
            (Self::Saturn, _) => 6,
            (Self::Rahu, RahuKetuExaltRule::ParashariTauSco) => 1,
            (Self::Rahu, RahuKetuExaltRule::RathGemSag) => 2,
            (Self::Ketu, RahuKetuExaltRule::ParashariTauSco) => 7,
            (Self::Ketu, RahuKetuExaltRule::RathGemSag) => 8,
        }
    }

    pub const fn debil_sign(self, rule: RahuKetuExaltRule) -> usize {
        (self.exalt_sign(rule) + 6) % 12
    }

    pub const fn owns_sign(self, sign: usize) -> bool {
        let s = sign % 12;
        match self {
            Self::Mars => s == 0 || s == 7,
            Self::Venus => s == 1 || s == 6,
            Self::Mercury => s == 2 || s == 5,
            Self::Moon => s == 3,
            Self::Sun => s == 4,
            Self::Jupiter => s == 8 || s == 11,
            Self::Saturn => s == 9 || s == 10,
            Self::Ketu => s == 7,
            Self::Rahu => s == 10,
        }
    }

    pub fn jaimini_dignity(self, sign: usize, rule: RahuKetuExaltRule) -> JaiminiDignityTier {
        let s = sign % 12;
        if s == self.exalt_sign(rule) {
            JaiminiDignityTier::Exalted
        } else if self.owns_sign(s) {
            JaiminiDignityTier::Own
        } else if s == self.debil_sign(rule) {
            JaiminiDignityTier::Debilitated
        } else {
            JaiminiDignityTier::Neutral
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JaiminiConfig {
    #[serde(default)]
    pub karaka: CharaKarakaConfig,
    #[serde(default)]
    pub arudha: ArudhaConfig,
    #[serde(default)]
    pub dasha: JaiminiDashaConfig,
}

impl Default for JaiminiConfig {
    fn default() -> Self {
        Self {
            karaka: CharaKarakaConfig::default(),
            arudha: ArudhaConfig::default(),
            dasha: JaiminiDashaConfig::default(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JaiminiReport {
    pub jd_ut: f64,
    pub lagna_sign: usize,
    pub lagna_lon_deg: f64,
    pub navagraha_lons: [f64; 9],
    pub karakas: Vec<CharaKarakaEntry>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub sthira_karakas: Vec<SthiraKarakaEntry>,
    #[serde(default)]
    pub naisargika_karakas: Vec<NaisargikaKarakaEntry>,
    #[serde(default)]
    pub bhava_karakas: Vec<BhavaKarakaEntry>,
    pub karakamsa_svamsa: KarakamsaSvamsaReport,
    pub arudha_report: ArudhaReport,
    pub dasha_result: JaiminiDashaResult,
}

pub fn extract_navagrahas(analysis: &FullChartAnalysis) -> Result<(usize, f64, [f64; 9]), String> {
    if !analysis.asc.is_finite() {
        return Err("Lagna/Ascendant required for Jaimini calculation".to_string());
    }
    let asc = mod_360(analysis.asc);
    let lagna_sign = ((asc / 30.0).floor() as usize) % 12;
    let find_name = |nm: &str| {
        analysis
            .planets
            .iter()
            .find(|p| p.name.eq_ignore_ascii_case(nm))
            .map(|p| mod_360(p.lon))
    };
    let sun = find_name("Sun").ok_or("Missing Sun")?;
    let moon = find_name("Moon").ok_or("Missing Moon")?;
    let mars = find_name("Mars").ok_or("Missing Mars")?;
    let merc = find_name("Mercury").ok_or("Missing Mercury")?;
    let jup = find_name("Jupiter").ok_or("Missing Jupiter")?;
    let ven = find_name("Venus").ok_or("Missing Venus")?;
    let sat = find_name("Saturn").ok_or("Missing Saturn")?;
    let rahu = find_name("Rahu")
        .or_else(|| find_name("North Node"))
        .or_else(|| find_name("True Node"))
        .or_else(|| find_name("Mean Node"))
        .ok_or("Missing Rahu / Lunar Node")?;
    let ketu = find_name("Ketu")
        .or_else(|| find_name("South Node"))
        .unwrap_or_else(|| mod_360(rahu + 180.0));
    Ok((lagna_sign, asc, [sun, moon, mars, merc, jup, ven, sat, rahu, ketu]))
}

pub fn compute_jaimini_report_raw(
    jd_ut: f64,
    lagna_lon_deg: f64,
    navagraha_lons: [f64; 9],
    cfg: &JaiminiConfig,
) -> JaiminiReport {
    let lagna_lon = mod_360(lagna_lon_deg);
    let lagna_sign = ((lagna_lon / 30.0).floor() as usize) % 12;
    let signs: [usize; 9] = std::array::from_fn(|i| ((mod_360(navagraha_lons[i]) / 30.0).floor() as usize) % 12);
    let (karakas, sthira_karakas, karakamsa_svamsa) =
        compute_chara_karakas(lagna_sign, &navagraha_lons, &signs, &cfg.karaka);
    let arudha_report =
        compute_arudhas_and_argala(lagna_sign, &navagraha_lons, &signs, &cfg.karaka, &cfg.arudha);
    let dasha_result =
        compute_jaimini_dasha(jd_ut, lagna_sign, &navagraha_lons, &signs, &cfg.karaka, &cfg.dasha);

    JaiminiReport {
        jd_ut,
        lagna_sign,
        lagna_lon_deg: lagna_lon,
        navagraha_lons,
        karakas,
        sthira_karakas,
        naisargika_karakas: naisargika_karakas(),
        bhava_karakas: bhava_karakas(),
        karakamsa_svamsa,
        arudha_report,
        dasha_result,
    }
}

pub fn compute_jaimini_from_analysis(
    analysis: &FullChartAnalysis,
    cfg: &JaiminiConfig,
) -> Result<JaiminiReport, String> {
    let (_, asc, lons) = extract_navagrahas(analysis)?;
    Ok(compute_jaimini_report_raw(analysis.jd_ut, asc, lons, cfg))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parabola_jaimini_ref_01_golden_matches_spec() {
        // PARABOLA-JAIMINI-REF-01:
        // Lagna Aq(10) 312.5°, Su 26.5°, Mo 38.25°, Ma 22.0°, Me 168.75°, Ju 104.0°, Ve 354.5°, Sa 275.5°, Ra 152.2°, Ke 332.2°
        let lons = [26.5, 38.25, 22.0, 168.75, 104.0, 354.5, 275.5, 152.2, 332.2];
        let rep7 = compute_jaimini_report_raw(2451545.0, 312.5, lons, &JaiminiConfig {
            karaka: CharaKarakaConfig {
                profile: CharaKarakaProfile::KnRaoSevenFixed,
                ..Default::default()
            },
            ..Default::default()
        });
        assert_eq!(rep7.karakas[0].role, "AK");
        assert_eq!(rep7.karakas[0].graha, Navagraha::Sun);
        assert_eq!(rep7.karakamsa_svamsa.ak_d9_sign, 7); // Scorpio (7)
        assert_eq!(rep7.karakamsa_svamsa.karakamsa_sign_in_d1, 7);
        assert_eq!(rep7.arudha_report.al_sign, 0); // Aries (Dual-lord Rahu Vi)
        assert_eq!(rep7.arudha_report.ul_sign, 6); // Libra (exception shifts Cp +9)
        assert_eq!(rep7.arudha_report.padas[4].sign, 5); // A5 Virgo (exception on Ge +9)
        assert_eq!(rep7.arudha_report.padas[6].sign, 8); // A7 Sagittarius

        // 8-karaka checks (Rahu promoted, Karakamsa uses raw 152.2° -> Capricorn 9, NOT inverted!)
        let rep8 = compute_jaimini_report_raw(2451545.0, 312.5, lons, &JaiminiConfig {
            karaka: CharaKarakaConfig {
                profile: CharaKarakaProfile::SanjayRathEightFixed,
                ..Default::default()
            },
            arudha: ArudhaConfig {
                exception_rule: ArudhaExceptionRule::LiteralNoException,
                tie_resolution: ArgalaTieResolution::StrengthTieBreak,
                ..Default::default()
            },
            dasha: JaiminiDashaConfig {
                school: JaiminiDashaSchool::ParasaraNarasimha,
                ..Default::default()
            },
        });
        assert_eq!(rep8.karakas[0].graha, Navagraha::Rahu);
        assert_eq!(rep8.karakamsa_svamsa.ak_d9_sign, 9); // Capricorn
        assert_eq!(rep8.arudha_report.ul_sign, 9); // Literal UL = Capricorn
        assert_eq!(rep8.arudha_report.padas[4].sign, 8); // Literal A5 = Sagittarius

        // Ketu (Pi 11, reverse) 11th vs 3rd Argala tie -> Obstructed (CountOnly) vs SurvivesByStrength (StrengthTieBreak)
        let k11_count = rep7.arudha_report.argala_from_ketu.iter().find(|e| e.argala_house == 11).unwrap();
        assert_eq!(k11_count.resolution, ArgalaResolution::Obstructed);
        let k11_str = rep8.arudha_report.argala_from_ketu.iter().find(|e| e.argala_house == 11).unwrap();
        assert_eq!(k11_str.resolution, ArgalaResolution::SurvivesByStrength);

        // Chara Dasha durations (1 Aq, 2 Pi, 3 Ar)
        let d_kn = &rep7.dasha_result.periods;
        assert_eq!((d_kn[0].sign, d_kn[0].years), (10, 5)); // Aq=5y (Rahu Vi)
        assert_eq!((d_kn[1].sign, d_kn[1].years), (11, 8)); // Pi=8y (KnRao)
        assert_eq!((d_kn[2].sign, d_kn[2].years), (0, 12)); // Ar=12y

        let d_pnr = &rep8.dasha_result.periods;
        assert_eq!((d_pnr[0].sign, d_pnr[0].years), (10, 5));
        assert_eq!((d_pnr[1].sign, d_pnr[1].years), (11, 9)); // +1 Exalted Jupiter
        assert_eq!((d_pnr[2].sign, d_pnr[2].years), (0, 12));

        // SingleLord K.N. Rao mode forces Saturn in Aquarius (Cp 9 -> 1y, AL=Sag)
        let rep_single = compute_jaimini_report_raw(2451545.0, 312.5, lons, &JaiminiConfig {
            karaka: CharaKarakaConfig {
                profile: CharaKarakaProfile::KnRaoSevenFixed,
                co_lord_mode: CoLordSelection::SingleLordClassicalOnly,
                ..Default::default()
            },
            ..Default::default()
        });
        assert_eq!(rep_single.arudha_report.al_sign, 8);
        assert_eq!(rep_single.dasha_result.periods[0].years, 1);
    }

    #[test]
    fn batch_d_jaimini_narayana_dual_offsets_saturn_and_karaka_ties() {
        // 1. Narayana Dasha Dual seed (Virgo = 5, 9th = Taurus even-footed? No, Virgo's 9th is Taurus = even-footed (1, not in Ari..Gem,Lib..Sag?Wait: Ta=1 -> odd-footed! Wait: Cancer's 9th = Pisces(11)=even, Gemini(2)'s 9th = Aquarius(10)=even -> use Gemini(2) or Virgo(5) with Ketu in seed? Better test Narayana directly via Virgo forward: 5+0=5, +4=9, +8=1, +9=2)
        let mut signs = [0usize; 9];
        signs[Navagraha::Jupiter.idx()] = 5;
        let lons_vir = [10.0, 40.0, 70.0, 100.0, 160.0, 190.0, 220.0, 250.0, 280.0];
        let mut signs_vir = signs;
        // Put Lagna = Virgo (5, Dual); 7th = Pisces (11). Ensure Virgo wins Rashi Bala by putting 3 planets in Virgo
        signs_vir[0] = 5;
        signs_vir[1] = 5;
        signs_vir[2] = 5;
        let nar = compute_jaimini_dasha(
            2451545.0, 5, &lons_vir, &signs_vir,
            &CharaKarakaConfig::default(),
            &JaiminiDashaConfig { kind: JaiminiDashaKind::Narayana, ..Default::default() },
        );
        let got_signs: Vec<usize> = nar.periods.iter().take(6).map(|p| p.sign).collect();
        // Virgo's 9th = Taurus(1, odd-footed -> forward!): Dual offsets [0,4,8,9,1,5] from 5 => [5, 9, 1, 2, 6, 10]
        assert_eq!(got_signs, vec![5, 9, 1, 2, 6, 10]);

        // Saturn in seed (Sagittarius = 8; 9th = Leo = 4 even-footed normally reverse!) -> Saturn forces dir_fwd=true & step=1!
        let mut signs_sat = [3usize; 9];
        signs_sat[Navagraha::Saturn.idx()] = 8;
        signs_sat[Navagraha::Sun.idx()] = 8;
        let nar_sat = compute_jaimini_dasha(
            2451545.0, 8, &lons_vir, &signs_sat,
            &CharaKarakaConfig::default(),
            &JaiminiDashaConfig { kind: JaiminiDashaKind::Narayana, ..Default::default() },
        );
        let sat_seq: Vec<usize> = nar_sat.periods.iter().take(4).map(|p| p.sign).collect();
        assert_eq!(sat_seq, vec![8, 9, 10, 11], "Saturn in seed must force forward regular +1");

        // 2. Rahu near 30° continuous (no jump from ~0° to 30°)
        let eff = karakas::karaka_effective_deg(Navagraha::Rahu, 29.9999999999995);
        assert!(eff < 1e-6);
    }
}
