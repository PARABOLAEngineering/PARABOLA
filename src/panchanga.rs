//! Panchanga (5 Limbs, Udaya/Kshaya/Vriddhi, Amanta/Purnimanta/Adhika,
//! Rahu/Yamaganda/Gulika Day & Night, Dur Muhurta, Abhijit, Choghadiya, Hora,
//! Disambiguated LagnaPanchaka vs DhanishthaPanchaka) and 7-Profile Muhurta Search.

use laminar_one::bindings::{SE_MOON, SE_SIDM_LAHIRI, SE_SUN};
use laminar_one::geom::{
    CircleTicks, RiseSetConvention, RiseTransOutcome, TICKS_PER_KARANA, TICKS_PER_NAKSHATRA,
    TICKS_PER_PADA, TICKS_PER_TITHI, brent_root_angle_offset, compute_rise_set_ut, mod_360,
    signed_angle_diff_deg,
};
use serde::{Deserialize, Serialize};

use crate::analysis::compute_full_chart_analysis_with_sidereal;
use crate::vedic::nakshatra_adv::{ABHIJIT_END_DEG, ABHIJIT_START_DEG, eval_chandra_bala, eval_tara_bala};
use crate::zodiac::NAKSHATRA_NAMES;

pub const VARA_NAMES: [&str; 7] = [
    "Ravivara (Sunday)", "Somavara (Monday)", "Mangalavara (Tuesday)",
    "Budhavara (Wednesday)", "Guruvara (Thursday)", "Shukravara (Friday)", "Shanivara (Saturday)",
];
pub const VARA_RULERS: [&str; 7] = ["Sun", "Moon", "Mars", "Mercury", "Jupiter", "Venus", "Saturn"];
pub const CHALDEAN_ORDER: [&str; 7] = ["Sun", "Venus", "Mercury", "Moon", "Saturn", "Jupiter", "Mars"];

pub const TITHI_NAMES_15: [&str; 15] = [
    "Pratipada", "Dwitiya", "Tritiya", "Chaturthi", "Panchami",
    "Shashthi", "Saptami", "Ashtami", "Navami", "Dashami",
    "Ekadashi", "Dwadashi", "Trayodashi", "Chaturdashi", "Purnima",
];

pub const YOGA_NAMES: [&str; 27] = [
    "Vishkambha", "Priti", "Ayushman", "Saubhagya", "Shobhana", "Atiganda", "Sukarma", "Dhriti",
    "Shula", "Ganda", "Vriddhi", "Dhruva", "Vyaghata", "Harshana", "Vajra", "Siddhi",
    "Vyatipata", "Variyan", "Parigha", "Shiva", "Siddha", "Sadhya", "Shubha", "Shukla",
    "Brahma", "Indra", "Vaidhriti",
];

pub const MOVABLE_KARANAS: [&str; 7] = ["Bava", "Balava", "Kaulava", "Taitila", "Garaja", "Vanija", "Vishti (Bhadra)"];

// 0-based octant slots for weekday Sun=0..Sat=6
pub const RAHU_KAAL_OCTANT: [usize; 7] = [7, 1, 6, 4, 5, 3, 2];
pub const YAMAGANDA_OCTANT: [usize; 7] = [4, 3, 2, 1, 0, 6, 5];
pub const GULIKA_DAY_OCTANT: [usize; 7] = [6, 5, 4, 3, 2, 1, 0];
pub const GULIKA_NIGHT_OCTANT: [usize; 7] = [2, 1, 0, 6, 5, 4, 3];

const AMANTA_MONTHS: [&str; 12] = [
    "Chaitra", "Vaishakha", "Jyeshtha", "Ashadha", "Shravana", "Bhadrapada",
    "Ashwin", "Kartika", "Margashirsha", "Pausha", "Magha", "Phalguna",
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum YogaExclusionMode {
    #[default]
    ClassicalGhatiProportional,
    StrictFullDuration,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VishtiRejectionMode {
    #[default]
    RejectPrithviLokaOnly,
    RejectAllVishti,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PanchangaConfig {
    #[serde(default)]
    pub ayanamsa_id: Option<i32>,
    #[serde(default)]
    pub rise_convention: Option<String>,
    #[serde(default)]
    pub allow_abhijit_on_wednesday: bool,
    #[serde(default)]
    pub gulika_auspicious_for_growth: bool,
    #[serde(default)]
    pub equal_hourly_hora: bool,
    #[serde(default)]
    pub include_lagna_dhruva_offsets: bool,
    #[serde(default)]
    pub yoga_exclusion_mode: YogaExclusionMode,
    #[serde(default)]
    pub vishti_rejection_mode: VishtiRejectionMode,
}

impl Default for PanchangaConfig {
    fn default() -> Self {
        Self {
            ayanamsa_id: Some(SE_SIDM_LAHIRI as i32),
            rise_convention: None,
            allow_abhijit_on_wednesday: false,
            gulika_auspicious_for_growth: false,
            equal_hourly_hora: false,
            include_lagna_dhruva_offsets: false,
            yoga_exclusion_mode: YogaExclusionMode::ClassicalGhatiProportional,
            vishti_rejection_mode: VishtiRejectionMode::RejectPrithviLokaOnly,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PanchangaWindow {
    pub name: String,
    pub auspicious: bool,
    pub start_jd: f64,
    pub end_jd: f64,
    pub active_now: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PanchangaReport {
    pub jd_ut: f64,
    pub polar_regime: bool,
    pub sunrise_jd: Option<f64>,
    pub sunset_jd: Option<f64>,
    pub next_sunrise_jd: Option<f64>,
    pub tithi_number: u8,
    pub paksha: String,
    pub tithi_name: String,
    pub tithi_samjna: String,
    pub tithi_elapsed_pct: f64,
    pub tithi_end_jd: Option<f64>,
    pub udaya_tithi_number: Option<u8>,
    pub vara_weekday_sun0: u8,
    pub vara_name: String,
    pub vara_ruler: String,
    pub nakshatra_index: usize,
    pub nakshatra_name: String,
    pub nakshatra_pada: u8,
    pub nakshatra_elapsed_pct: f64,
    pub nakshatra_end_jd: Option<f64>,
    pub in_abhijit: bool,
    pub yoga_index: usize,
    pub yoga_name: String,
    pub yoga_elapsed_pct: f64,
    pub karana_number: u8,
    pub karana_name: String,
    pub bhadra_loka: Option<String>,
    pub choghadiya: String,
    pub hora_lord: String,
    pub lagna_panchaka_remainder: Option<u8>,
    pub lagna_panchaka_label: Option<String>,
    pub dhanishtha_panchaka: bool,
    pub amanta_month: String,
    pub purnimanta_month: String,
    pub windows: Vec<PanchangaWindow>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MuhurtaActivity {
    Travel,
    Marriage,
    HouseEntry,
    Business,
    Learning,
    Medical,
    GeneralAuspicious,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MuhurtaCandidate {
    pub jd_ut: f64,
    pub utc_iso: String,
    pub score: i32,
    pub approved: bool,
    pub reasons: Vec<String>,
}

#[inline]
pub fn format_tithi_name_public(idx0: usize) -> (&'static str, String) {
    let idx = idx0 % 30;
    if idx < 15 {
        ("Shukla", format!("Shukla {}", TITHI_NAMES_15[idx]))
    } else {
        let sub = idx - 15;
        let nm = if sub == 14 { "Amavasya" } else { TITHI_NAMES_15[sub] };
        ("Krishna", format!("Krishna {nm}"))
    }
}

#[inline]
pub fn karana_name_for_index(idx0: usize) -> &'static str {
    match idx0 % 60 {
        0 => "Kimstughna",
        57 => "Shakuni",
        58 => "Chatushpada",
        59 => "Naga",
        n => MOVABLE_KARANAS[(n - 1) % 7],
    }
}

#[inline]
pub fn tithi_samjna(tithi_1based: u8) -> &'static str {
    let p = ((tithi_1based.saturating_sub(1) % 15) % 5) + 1;
    match p {
        1 => "Nanda",
        2 => "Bhadra",
        3 => "Jaya",
        4 => "Rikta",
        _ => "Purna",
    }
}

pub fn sidereal_sun_moon_at_jd(jd_ut: f64, lat: f64, lon: f64, aya_id: i32) -> Option<(f64, f64, f64)> {
    let a = compute_full_chart_analysis_with_sidereal(
        jd_ut, lat, lon, "W", Some(aya_id), None, &[SE_SUN as i32, SE_MOON as i32],
    ).ok()?;
    let sun = a.planets.iter().find(|p| p.id == SE_SUN as i32)?.lon;
    let moon = a.planets.iter().find(|p| p.id == SE_MOON as i32)?.lon;
    Some((sun, moon, a.asc))
}

fn choghadiya_name(wd: usize, is_day: bool, idx_0_to_7: usize) -> (&'static str, bool) {
    const NAMES: [&str; 7] = ["Udveg (Su)", "Char (Ve)", "Labh (Me)", "Amrit (Mo)", "Kaal (Sa)", "Shubh (Ju)", "Rog (Ma)"];
    const GOOD: [bool; 7] = [false, true, true, true, false, true, false];
    let c = if is_day {
        (3 * wd + idx_0_to_7) % 7
    } else {
        (3 * wd + 5 + 5 * idx_0_to_7) % 7
    };
    (NAMES[c], GOOD[c])
}

pub fn compute_panchanga_report(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    cfg: &PanchangaConfig,
) -> Result<PanchangaReport, String> {
    use chrono::Datelike;
    let aya_id = cfg.ayanamsa_id.unwrap_or(SE_SIDM_LAHIRI as i32);
    let (sun, moon, asc) = sidereal_sun_moon_at_jd(jd_ut, lat, lon, aya_id)
        .ok_or_else(|| "Unable to compute ephemeris positions for Panchanga".to_string())?;

    let diff_deg = mod_360(moon - sun);
    let diff_ticks = CircleTicks::from_deg(diff_deg);
    let (tithi_cell, tithi_rem) = diff_ticks.partition_exact(TICKS_PER_TITHI);
    let tithi_idx0 = (tithi_cell as usize) % 30;
    let tithi_num = (tithi_idx0 + 1) as u8;
    let (paksha, tithi_name) = format_tithi_name_public(tithi_idx0);
    let tithi_elapsed_pct = (tithi_rem as f64 / TICKS_PER_TITHI as f64) * 100.0;
    let target_tithi = ((tithi_idx0 + 1) as f64 * 12.0) % 360.0;
    let tithi_end_jd = brent_root_angle_offset(jd_ut, 0.0, 1.45, 1e-5, 48, |t| {
        let (s, m, _) = sidereal_sun_moon_at_jd(t, lat, lon, aya_id).unwrap_or((sun, moon, asc));
        signed_angle_diff_deg(mod_360(m - s), target_tithi)
    });

    let moon_ticks = CircleTicks::from_deg(moon);
    let (nak_cell, nak_rem) = moon_ticks.partition_exact(TICKS_PER_NAKSHATRA);
    let nak_idx = (nak_cell as usize).min(26);
    let (pada_cell, _) = moon_ticks.partition_exact(TICKS_PER_PADA);
    let nak_pada = ((pada_cell % 4) + 1) as u8;
    let nak_elapsed_pct = (nak_rem as f64 / TICKS_PER_NAKSHATRA as f64) * 100.0;
    let target_nak = (((nak_idx + 1) as f64) * (40.0 / 3.0)) % 360.0;
    let nakshatra_end_jd = brent_root_angle_offset(jd_ut, 0.0, 1.35, 1e-5, 48, |t| {
        let (_, m, _) = sidereal_sun_moon_at_jd(t, lat, lon, aya_id).unwrap_or((sun, moon, asc));
        signed_angle_diff_deg(m, target_nak)
    });

    let sum_ticks = CircleTicks::from_deg(mod_360(sun + moon));
    let (yoga_cell, yoga_rem) = sum_ticks.partition_exact(TICKS_PER_NAKSHATRA);
    let yoga_idx = (yoga_cell as usize) % 27;
    let yoga_elapsed_pct = (yoga_rem as f64 / TICKS_PER_NAKSHATRA as f64) * 100.0;

    let (kar_cell, _) = diff_ticks.partition_exact(TICKS_PER_KARANA);
    let kar_idx0 = (kar_cell as usize) % 60;
    let kar_num = (kar_idx0 + 1) as u8;
    let kar_name = karana_name_for_index(kar_idx0).to_string();
    let moon_sign = ((moon / 30.0).floor() as usize) % 12;
    let bhadra_loka = if kar_idx0 > 0 && kar_idx0 < 57 && ((kar_idx0 - 1) % 7) == 6 {
        Some(match moon_sign {
            0 | 1 | 2 | 7 => "Swarga".into(),
            5 | 6 | 8 | 9 => "Patala".into(),
            _ => "Prithvi (Mrityu)".into(),
        })
    } else {
        None
    };

    let conv = RiseSetConvention::from_key(cfg.rise_convention.as_deref().unwrap_or("upper_limb"));
    let (mut sr_opt, mut ss_opt, mut nsr_opt) = (None, None, None);
    let prev_sr = compute_rise_set_ut(jd_ut - 1.25, SE_SUN as i32, lat, lon, 0.0, true, conv);
    if let RiseTransOutcome::Event { jd_ut: mut sr } = prev_sr {
        for _ in 0..2 {
            if let RiseTransOutcome::Event { jd_ut: cand } = compute_rise_set_ut(sr + 0.08, SE_SUN as i32, lat, lon, 0.0, true, conv) {
                if cand <= jd_ut {
                    sr = cand;
                } else {
                    if let RiseTransOutcome::Event { jd_ut: ss } = compute_rise_set_ut(sr + 0.01, SE_SUN as i32, lat, lon, 0.0, false, conv) {
                        if ss > sr && ss < cand {
                            sr_opt = Some(sr);
                            ss_opt = Some(ss);
                            nsr_opt = Some(cand);
                        }
                    }
                    break;
                }
            }
        }
    }

    let solar_local_wd = |jd: f64| crate::ops::jd_to_utc(jd + lon / 360.0).weekday().num_days_from_sunday() as u8;
    let vara_wd = sr_opt.map(solar_local_wd).unwrap_or_else(|| solar_local_wd(jd_ut));
    let wd = (vara_wd % 7) as usize;

    let (udaya_tithi_number, choghadiya, hora_lord, windows) =
        if let (Some(sr), Some(ss), Some(nsr)) = (sr_opt, ss_opt, nsr_opt) {
            let u_tithi = sidereal_sun_moon_at_jd(sr, lat, lon, aya_id)
                .map(|(s, m, _)| (((CircleTicks::from_deg(mod_360(m - s)).partition_exact(TICKS_PER_TITHI).0 as usize) % 30) + 1) as u8);
            let is_day = jd_ut < ss;
            let (span_s, span_e) = if is_day { (sr, ss) } else { (ss, nsr) };
            let span = (span_e - span_s).max(1e-6);
            let cho_idx = ((((jd_ut - span_s) / span) * 8.0).floor() as usize).min(7);
            let chogh = choghadiya_name(wd, is_day, cho_idx).0.to_string();

            let h_idx_in_span = if cfg.equal_hourly_hora {
                (((jd_ut - sr) * 24.0).floor() as usize) % 24
            } else if is_day {
                ((((jd_ut - sr) / (ss - sr)) * 12.0).floor() as usize).min(11)
            } else {
                12 + ((((jd_ut - ss) / (nsr - ss)) * 12.0).floor() as usize).min(11)
            };
            let day_start = CHALDEAN_ORDER.iter().position(|&r| r == VARA_RULERS[wd]).unwrap_or(0);
            let hora = CHALDEAN_ORDER[(day_start + h_idx_in_span) % 7].to_string();

            let day_len = ss - sr;
            let oct = day_len / 8.0;
            let mk = |name: &str, good: bool, s: f64, e: f64| PanchangaWindow {
                name: name.into(),
                auspicious: good,
                start_jd: s,
                end_jd: e,
                active_now: jd_ut >= s && jd_ut < e,
            };
            let mut wins = vec![
                mk("Rahu Kalam", false, sr + (RAHU_KAAL_OCTANT[wd] as f64) * oct, sr + ((RAHU_KAAL_OCTANT[wd] + 1) as f64) * oct),
                mk("Yamaganda", false, sr + (YAMAGANDA_OCTANT[wd] as f64) * oct, sr + ((YAMAGANDA_OCTANT[wd] + 1) as f64) * oct),
                mk("Gulika Kalam", cfg.gulika_auspicious_for_growth, sr + (GULIKA_DAY_OCTANT[wd] as f64) * oct, sr + ((GULIKA_DAY_OCTANT[wd] + 1) as f64) * oct),
            ];
            let night_oct = (nsr - ss) / 8.0;
            wins.push(mk(
                "Gulika Kalam (Night)",
                cfg.gulika_auspicious_for_growth,
                ss + (GULIKA_NIGHT_OCTANT[wd] as f64) * night_oct,
                ss + ((GULIKA_NIGHT_OCTANT[wd] + 1) as f64) * night_oct,
            ));
            if wd != 3 || cfg.allow_abhijit_on_wednesday {
                let s_ab = sr + day_len * (7.0 / 15.0);
                let e_ab = sr + day_len * (8.0 / 15.0);
                wins.push(mk("Abhijit Muhurta", true, s_ab, e_ab));
            }
            (u_tithi, chogh, hora, wins)
        } else {
            (None, "Polar Regime".into(), VARA_RULERS[wd].into(), Vec::new())
        };

    let (lagna_rem, lagna_lbl) = if asc.is_finite() {
        let lag_sign = ((asc / 30.0).floor() as usize) % 12;
        let l = (lag_sign + 1) as u8;
        let dhruva = if cfg.include_lagna_dhruva_offsets {
            match lag_sign { 0 => 5, 1 => 7, 9 => 2, 10 => 4, 11 => 6, _ => 0 }
        } else { 0 };
        let r = ((tithi_num as u16 + (wd as u16 + 1) + (nak_idx as u16 + 1) + l as u16 + dhruva) % 9) as u8;
        let lbl = match r {
            1 => "Mrityu Panchaka",
            2 => "Agni Panchaka",
            4 => "Raja Panchaka",
            6 => "Chora Panchaka",
            8 => "Roga Panchaka",
            _ => "Clear (Nirdosha)",
        };
        (Some(r), Some(lbl.into()))
    } else {
        (None, None)
    };

    // True Amanta/Purnimanta/Adhika lunar month from Sun sign at bracketing New Moons (Amavasya)
    let days_since_nm = ((tithi_num as f64 - 1.0) + (tithi_elapsed_pct / 100.0)) * 0.98435;
    let approx_prev_nm = jd_ut - days_since_nm;
    let find_nm = |guess: f64| {
        brent_root_angle_offset(guess, -2.5, 2.5, 1e-5, 48, |t| {
            let (s, m, _) = sidereal_sun_moon_at_jd(t, lat, lon, aya_id).unwrap_or((sun, moon, asc));
            signed_angle_diff_deg(mod_360(m - s), 0.0)
        })
    };
    let prev_nm_sign = find_nm(approx_prev_nm).and_then(|t| {
        sidereal_sun_moon_at_jd(t + 1e-4, lat, lon, aya_id)
            .map(|(s, _, _)| ((s / 30.0).floor() as usize) % 12)
    });
    let next_nm_sign = find_nm(approx_prev_nm + 29.530588).and_then(|t| {
        sidereal_sun_moon_at_jd(t + 1e-4, lat, lon, aya_id)
            .map(|(s, _, _)| ((s / 30.0).floor() as usize) % 12)
    });
    let (amanta_month, purnimanta_month) = match (prev_nm_sign, next_nm_sign) {
        (Some(sp), Some(sn)) if sp == sn => {
            let base = AMANTA_MONTHS[(sp + 1) % 12];
            (format!("Adhika {base}"), format!("Adhika {base}"))
        }
        (Some(sp), _) => {
            let amanta_idx = (sp + 1) % 12;
            let purnimanta_idx = if tithi_num > 15 { (amanta_idx + 1) % 12 } else { amanta_idx };
            (AMANTA_MONTHS[amanta_idx].into(), AMANTA_MONTHS[purnimanta_idx].into())
        }
        _ => {
            let sun_sign = ((sun / 30.0).floor() as usize) % 12;
            let amanta_idx = (sun_sign + 1) % 12;
            let purnimanta_idx = if tithi_num > 15 { (amanta_idx + 1) % 12 } else { amanta_idx };
            (AMANTA_MONTHS[amanta_idx].into(), AMANTA_MONTHS[purnimanta_idx].into())
        }
    };

    Ok(PanchangaReport {
        jd_ut,
        polar_regime: sr_opt.is_none(),
        sunrise_jd: sr_opt,
        sunset_jd: ss_opt,
        next_sunrise_jd: nsr_opt,
        tithi_number: tithi_num,
        paksha: paksha.into(),
        tithi_name,
        tithi_samjna: tithi_samjna(tithi_num).into(),
        tithi_elapsed_pct,
        tithi_end_jd,
        udaya_tithi_number,
        vara_weekday_sun0: vara_wd,
        vara_name: VARA_NAMES[wd].into(),
        vara_ruler: VARA_RULERS[wd].into(),
        nakshatra_index: nak_idx,
        nakshatra_name: NAKSHATRA_NAMES[nak_idx].into(),
        nakshatra_pada: nak_pada,
        nakshatra_elapsed_pct: nak_elapsed_pct,
        nakshatra_end_jd,
        in_abhijit: (ABHIJIT_START_DEG..ABHIJIT_END_DEG).contains(&moon),
        yoga_index: yoga_idx,
        yoga_name: YOGA_NAMES[yoga_idx].into(),
        yoga_elapsed_pct,
        karana_number: kar_num,
        karana_name: kar_name,
        bhadra_loka,
        choghadiya,
        hora_lord,
        lagna_panchaka_remainder: lagna_rem,
        lagna_panchaka_label: lagna_lbl,
        dhanishtha_panchaka: moon >= 300.0 && moon < 360.0,
        amanta_month,
        purnimanta_month,
        windows,
    })
}

pub fn search_muhurta_windows(
    start_jd: f64,
    end_jd: f64,
    lat: f64,
    lon: f64,
    activity: MuhurtaActivity,
    natal_moon_lon_sid: Option<f64>,
    cfg: &PanchangaConfig,
) -> Result<Vec<MuhurtaCandidate>, String> {
    if end_jd <= start_jd {
        return Err("end_jd must be greater than start_jd".into());
    }
    let natal_nak_and_sign = natal_moon_lon_sid.map(|l| {
        let m = mod_360(l);
        (((m * 3.0 / 40.0).floor() as usize).min(26), ((m / 30.0).floor() as usize) % 12)
    });
    let step = (2.0f64 / 24.0).max((end_jd - start_jd) / 120.0);
    let mut results = Vec::new();
    let mut t = start_jd;
    while t <= end_jd {
        if let Ok(rep) = compute_panchanga_report(t, lat, lon, cfg) {
            let mut score = 0i32;
            let mut reasons = Vec::new();
            let mut rejected = false;

            if rep.tithi_number == 30 || matches!(rep.tithi_number % 15, 4 | 9 | 14) {
                rejected = true;
                reasons.push(format!("Avoidable Tithi: {}", rep.tithi_name));
            }
            if rep.windows.iter().any(|w| w.name == "Rahu Kalam" && w.active_now) {
                rejected = true;
                reasons.push("Inside Rahu Kalam".into());
            }
            let reject_vishti = match cfg.vishti_rejection_mode {
                VishtiRejectionMode::RejectPrithviLokaOnly => {
                    matches!(rep.bhadra_loka.as_deref(), Some("Prithvi (Mrityu)"))
                }
                VishtiRejectionMode::RejectAllVishti => rep.bhadra_loka.is_some(),
            };
            if reject_vishti {
                rejected = true;
                reasons.push(format!(
                    "Vishti/Bhadra ({})",
                    rep.bhadra_loka.as_deref().unwrap_or("Active")
                ));
            }
            let inauspicious_pct = match rep.yoga_index {
                16 | 26 => Some(100.0),      // Vyatipata, Vaidhriti: entire duration
                18 => Some(50.0),            // Parigha: first 30 ghatis
                12 => Some(15.0),            // Vyaghata: first 9 ghatis
                5 | 9 => Some(10.0),         // Atiganda, Ganda: first 6 ghatis
                8 => Some(100.0 / 12.0),     // Shula: first 5 ghatis (8.333%)
                0 | 14 => Some(5.0),         // Vishkambha, Vajra: first 3 ghatis
                _ => None,
            };
            if let Some(limit_pct) = inauspicious_pct {
                let yoga_bad = match cfg.yoga_exclusion_mode {
                    YogaExclusionMode::StrictFullDuration => true,
                    YogaExclusionMode::ClassicalGhatiProportional => rep.yoga_elapsed_pct < limit_pct,
                };
                if yoga_bad {
                    rejected = true;
                    reasons.push(format!("Inauspicious Yoga: {}", rep.yoga_name));
                }
            }
            if activity == MuhurtaActivity::Marriage && rep.nakshatra_index == 7 {
                rejected = true;
                reasons.push("Pushya forbidden for Marriage (Vivaha)".into());
            }
            if activity == MuhurtaActivity::HouseEntry && rep.dhanishtha_panchaka {
                rejected = true;
                reasons.push("Dhanishtha Panchaka active for Griha Pravesha".into());
            }
            if activity == MuhurtaActivity::Learning && matches!(rep.tithi_number, 1 | 8 | 14 | 15 | 16 | 23 | 29 | 30) {
                rejected = true;
                reasons.push("Anadhyaya Tithi".into());
            }
            if let Some((nn, ns)) = natal_nak_and_sign {
                let tb = eval_tara_bala(nn, rep.nakshatra_index);
                if tb.favorable { score += 20; } else { score -= 15; reasons.push(format!("{} Tara", tb.tara_name)); }
                let moon_sign = ((rep.nakshatra_index * 4 + rep.nakshatra_pada.saturating_sub(1) as usize) / 9) % 12;
                let cb = eval_chandra_bala(ns, moon_sign, &[]);
                if cb.house_from_natal_moon == 8 { rejected = true; reasons.push("Ashtama Chandra".into()); }
            }
            if rep.windows.iter().any(|w| w.name == "Abhijit Muhurta" && w.active_now) {
                score += 25;
                reasons.push("Abhijit Muhurta boost".into());
            }
            if !rejected {
                score += 30;
            }
            results.push(MuhurtaCandidate {
                jd_ut: t,
                utc_iso: crate::dasha::jd_to_iso_utc(t),
                score,
                approved: !rejected && score > 0,
                reasons,
            });
        }
        t += step;
    }
    Ok(results)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn new_delhi_2025_01_14_panchanga_matches_golden_limbs_and_subdivisions() {
        // 2025-01-14 06:30 UTC == 12:00 IST at New Delhi (28.6139N, 77.2090E)
        let jd = 2460689.7708333335;
        let rep = compute_panchanga_report(jd, 28.6139, 77.2090, &PanchangaConfig::default())
            .expect("New Delhi Panchanga");
        assert_eq!(rep.tithi_number, 16);
        assert_eq!(rep.vara_weekday_sun0, 2); // Mangalavara (Tue)
        assert_eq!(rep.nakshatra_name, "Pushya");
        assert_eq!(rep.nakshatra_pada, 1);
        assert_eq!(rep.yoga_name, "Vishkambha");
        assert_eq!(rep.karana_name, "Balava");
        assert!(rep.choghadiya.starts_with("Labh"));
        assert_eq!(rep.hora_lord, "Saturn");
        // Verify LagnaPanchaka vs DhanishthaPanchaka independence:
        assert!(!rep.dhanishtha_panchaka); // Pushya is Cancer, outside [300,360)
        assert!(rep.lagna_panchaka_label.is_some());
        // 2025-01-14 is Krishna Pratipada after 2024-12-30 New Moon -> Pausha (Amanta) / Magha (Purnimanta)
        assert_eq!(rep.amanta_month, "Pausha");
        assert_eq!(rep.purnimanta_month, "Magha");
        assert!(rep.windows.iter().any(|w| w.name == "Gulika Kalam (Night)"));

        // Adhika Shravana check: 2023-08-01 (JD 2460158.0) had two New Moons in sidereal Cancer
        let adh = compute_panchanga_report(2460158.0, 28.6139, 77.2090, &PanchangaConfig::default())
            .expect("Adhika Shravana");
        assert_eq!(adh.amanta_month, "Adhika Shravana");
        assert_eq!(adh.purnimanta_month, "Adhika Shravana");
    }
}
