//! Master of the Nativity: Classical Hellenistic (*Epikratetor* -> *Oikodespotes*
//! & *Kurios*), Firmicus Maternus (*Dominus Geniturae* IV.19), and Medieval Perso-Arabic
//! (*Almuten Figuris* — Ibn Ezra, Schoener, Bonatti).
//!
//! Core doctrinal invariant: the **Sun can never be Master of the Nativity**.

use std::os::raw::c_char;

use chrono::Datelike;
use laminar_one::bindings::{
    SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SUN, SE_URANUS, SEFLG_SPEED, SEFLG_SWIEPH, swe_calc_ut,
    swe_houses_ex2,
};
use laminar_one::geom::{
    RiseSetConvention, RiseTransOutcome, brent_root_angle_offset, compute_rise_set_ut, mod_360,
    shortest_separation_deg, signed_angle_diff_deg,
};
use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;
use crate::panchanga::{CHALDEAN_ORDER, VARA_RULERS};
use crate::tropical::dignity::{
    BoundsProfile, ClassicalPlanet, SolarProximityState, TriplicityProfile, bounds_ruler,
    face_lord, sign_domicile_lord, sign_exaltation_lord, triplicity_lords,
};
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum MasterPlanet {
    Sun,
    Moon,
    Mercury,
    Venus,
    Mars,
    Jupiter,
    Saturn,
    Uranus,
    Neptune,
    Pluto,
}

impl MasterPlanet {
    pub const CLASSICAL: [Self; 7] = [
        Self::Sun,
        Self::Moon,
        Self::Mercury,
        Self::Venus,
        Self::Mars,
        Self::Jupiter,
        Self::Saturn,
    ];

    pub const MODERN_OUTERS: [Self; 3] = [Self::Uranus, Self::Neptune, Self::Pluto];

    pub const ALL: [Self; 10] = [
        Self::Sun,
        Self::Moon,
        Self::Mercury,
        Self::Venus,
        Self::Mars,
        Self::Jupiter,
        Self::Saturn,
        Self::Uranus,
        Self::Neptune,
        Self::Pluto,
    ];

    #[inline]
    pub const fn idx(self) -> usize {
        match self {
            Self::Sun => 0,
            Self::Moon => 1,
            Self::Mercury => 2,
            Self::Venus => 3,
            Self::Mars => 4,
            Self::Jupiter => 5,
            Self::Saturn => 6,
            Self::Uranus => 7,
            Self::Neptune => 8,
            Self::Pluto => 9,
        }
    }

    #[inline]
    pub const fn name(self) -> &'static str {
        match self {
            Self::Sun => "Sun",
            Self::Moon => "Moon",
            Self::Mercury => "Mercury",
            Self::Venus => "Venus",
            Self::Mars => "Mars",
            Self::Jupiter => "Jupiter",
            Self::Saturn => "Saturn",
            Self::Uranus => "Uranus",
            Self::Neptune => "Neptune",
            Self::Pluto => "Pluto",
        }
    }

    #[inline]
    pub const fn is_modern_outer(self) -> bool {
        matches!(self, Self::Uranus | Self::Neptune | Self::Pluto)
    }

    #[inline]
    pub const fn as_classical(self) -> Option<ClassicalPlanet> {
        match self {
            Self::Sun => Some(ClassicalPlanet::Sun),
            Self::Moon => Some(ClassicalPlanet::Moon),
            Self::Mercury => Some(ClassicalPlanet::Mercury),
            Self::Venus => Some(ClassicalPlanet::Venus),
            Self::Mars => Some(ClassicalPlanet::Mars),
            Self::Jupiter => Some(ClassicalPlanet::Jupiter),
            Self::Saturn => Some(ClassicalPlanet::Saturn),
            Self::Uranus | Self::Neptune | Self::Pluto => None,
        }
    }

    #[inline]
    pub const fn from_classical(p: ClassicalPlanet) -> Self {
        match p {
            ClassicalPlanet::Sun => Self::Sun,
            ClassicalPlanet::Moon => Self::Moon,
            ClassicalPlanet::Mercury => Self::Mercury,
            ClassicalPlanet::Venus => Self::Venus,
            ClassicalPlanet::Mars => Self::Mars,
            ClassicalPlanet::Jupiter => Self::Jupiter,
            ClassicalPlanet::Saturn => Self::Saturn,
        }
    }

    #[inline]
    pub const fn modern_domicile_sign(self) -> Option<usize> {
        match self {
            Self::Pluto => Some(7),    // Scorpio
            Self::Uranus => Some(10),  // Aquarius
            Self::Neptune => Some(11), // Pisces
            _ => None,
        }
    }

    #[inline]
    pub fn owns_sign(self, sign: usize, allow_modern: bool) -> bool {
        if let Some(cp) = self.as_classical() {
            return cp.owns_sign(sign);
        }
        allow_modern && self.modern_domicile_sign() == Some(sign % 12)
    }

    #[inline]
    pub fn mean_speed_deg_per_day(self) -> f64 {
        match self.as_classical() {
            Some(cp) => cp.mean_speed_deg_per_day(),
            None => match self {
                Self::Uranus => 360.0 / (84.01 * 365.25),
                Self::Neptune => 360.0 / (164.79 * 365.25),
                Self::Pluto => 360.0 / (247.94 * 365.25),
                _ => 0.01,
            },
        }
    }
}

impl From<ClassicalPlanet> for MasterPlanet {
    #[inline]
    fn from(p: ClassicalPlanet) -> Self {
        Self::from_classical(p)
    }
}

impl PartialEq<ClassicalPlanet> for MasterPlanet {
    #[inline]
    fn eq(&self, other: &ClassicalPlanet) -> bool {
        self.as_classical() == Some(*other)
    }
}

impl PartialEq<MasterPlanet> for ClassicalPlanet {
    #[inline]
    fn eq(&self, other: &MasterPlanet) -> bool {
        other.as_classical() == Some(*self)
    }
}

#[inline]
pub const fn modern_co_domicile_lord(sign: usize) -> Option<MasterPlanet> {
    match sign % 12 {
        7 => Some(MasterPlanet::Pluto),
        10 => Some(MasterPlanet::Uranus),
        11 => Some(MasterPlanet::Neptune),
        _ => None,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MasterLens {
    #[default]
    Medieval,
    Hellenistic,
    Modern,
    Vedic,
    Astronomy,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AlmutenVariant {
    #[default]
    IbnEzraZoller,
    IbnEzraSectTriplicity,
    SchoenerMontulmo,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum HellenisticMasterMethod {
    #[default]
    PorphyryAntiochus,
    ValensBound,
    FirmicusMaternus,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LuminaryMasterPolicy {
    #[default]
    ExcludeSunOnly,
    ExcludeBothLights,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SyzygyFullMoonRule {
    #[default]
    AboveHorizonAtSyzygy,
    AboveHorizonAtBirth,
    AlwaysMoon,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AlmutenHouseMode {
    #[default]
    WholeSign,
    ChartCusps,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MasterOfNativityConfig {
    #[serde(default)]
    pub lens: MasterLens,
    #[serde(default)]
    pub almuten_variant: AlmutenVariant,
    #[serde(default)]
    pub bounds: BoundsProfile,
    #[serde(default)]
    pub triplicity: TriplicityProfile,
    #[serde(default)]
    pub swap_8th_9th: bool,
    #[serde(default)]
    pub require_witnessing_asc: bool,
    #[serde(default)]
    pub hellenistic_method: HellenisticMasterMethod,
    #[serde(default)]
    pub luminary_policy: LuminaryMasterPolicy,
    #[serde(default)]
    pub syzygy_full_moon_rule: SyzygyFullMoonRule,
    #[serde(default)]
    pub almuten_house_mode: AlmutenHouseMode,
    #[serde(default)]
    pub chariot_mitigates_combustion: bool,
    #[serde(default)]
    pub allow_modern_planets: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HylegicalPlaceScore {
    pub name: String,
    pub lon_deg: f64,
    pub sign_name: String,
    pub domicile: ClassicalPlanet,
    #[serde(skip_serializing_if = "Option::is_none", default)]
    pub modern_co_domicile: Option<MasterPlanet>,
    pub exaltation: Option<ClassicalPlanet>,
    pub triplicities: Vec<ClassicalPlanet>,
    pub bound: ClassicalPlanet,
    pub face: ClassicalPlanet,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmutenPlanetRow {
    pub planet: MasterPlanet,
    pub essential_pts: i32,
    pub day_pts: i32,
    pub hour_pts: i32,
    pub house_pts: i32,
    pub total_pts: i32,
    pub witnesses_asc: bool,
    pub eligible_as_master: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub disqualification_reason: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KuriosCandidate {
    pub planet: MasterPlanet,
    pub roles: Vec<String>,
    pub house_angularity: String,
    pub witnesses_asc_or_moon: bool,
    pub dignity_hits: i32,
    pub eligible_as_kurios: bool,
    pub witnesses_asc: bool,
    pub witnesses_moon: bool,
    pub solar_proximity: String,
    pub in_sect: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PrenatalSyzygyInfo {
    pub kind: String,
    pub active_lon: f64,
    pub active_luminary: ClassicalPlanet,
    pub sign_name: String,
    pub rule_note: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DisqualificationRecord {
    pub planet: MasterPlanet,
    pub role: String,
    pub reason: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MasterOfNativityReport {
    pub lens: MasterLens,
    pub variant: AlmutenVariant,
    #[serde(default)]
    pub allow_modern_planets: bool,
    pub headline_badge: String,
    pub master_planet: MasterPlanet,
    pub master_basis: String,
    pub hellenistic_method: HellenisticMasterMethod,
    pub luminary_policy: LuminaryMasterPolicy,
    pub almuten_winner: MasterPlanet,
    pub almuten_raw_leader: MasterPlanet,
    pub almuten_rows: Vec<AlmutenPlanetRow>,
    pub hylegical_places: Vec<HylegicalPlaceScore>,
    pub essential_checksum: i32,
    pub prenatal_syzygy: PrenatalSyzygyInfo,
    pub day_lord: ClassicalPlanet,
    pub hour_lord: ClassicalPlanet,
    pub predominator_name: String,
    pub predominator_lon: f64,
    pub predominator_sign: String,
    pub predominator_house: usize,
    pub predominator_steps: Vec<String>,
    pub predominator_trace: String,
    pub predominator_domicile_lord: ClassicalPlanet,
    pub oikodespotes_winner: MasterPlanet,
    pub oikodespotes_basis: String,
    /// Legacy alias guaranteed to hold an eligible non-Solar Oikodespotes winner.
    pub oikodespotes_domicile: MasterPlanet,
    pub oikodespotes_bound: ClassicalPlanet,
    pub firmicus_dominus: MasterPlanet,
    pub firmicus_trace: String,
    pub kurios_winner: MasterPlanet,
    pub kurios_candidates: Vec<KuriosCandidate>,
    pub disqualifications: Vec<DisqualificationRecord>,
    pub chart_ruler: ClassicalPlanet,
}

#[inline]
fn sign_of(lon: f64) -> usize {
    ((mod_360(lon) / 30.0).floor() as usize) % 12
}

#[inline]
fn wsh_of(lon: f64, asc_sign: usize) -> usize {
    ((sign_of(lon) as i32 - asc_sign as i32).rem_euclid(12) as usize) + 1
}

#[inline]
fn sign_delta(from_s: usize, to_s: usize) -> usize {
    ((to_s as i32 - from_s as i32).rem_euclid(12)) as usize
}

#[inline]
fn witnesses_whole_sign(p_sign: usize, target_sign: usize) -> bool {
    !matches!(sign_delta(target_sign, p_sign), 1 | 5 | 7 | 11)
}

#[inline]
fn is_above_horizon(lon: f64, asc_deg: f64) -> bool {
    let rel = mod_360(lon - asc_deg);
    rel >= 180.0 || rel == 0.0
}

fn solar_proximity_for(p: MasterPlanet, p_lon: f64, sun_lon: f64) -> SolarProximityState {
    if p == MasterPlanet::Sun {
        return SolarProximityState::ChartSun;
    }
    let sep = shortest_separation_deg(p_lon, sun_lon);
    if sep <= 17.0 / 60.0 {
        SolarProximityState::Cazimi
    } else if sep < 8.5 {
        SolarProximityState::Combust
    } else if sep < 15.0 {
        SolarProximityState::UnderBeams
    } else {
        SolarProximityState::FreeOfSun
    }
}

fn solar_proximity_label(state: SolarProximityState) -> &'static str {
    match state {
        SolarProximityState::ChartSun => "ChartSun",
        SolarProximityState::Cazimi => "Cazimi",
        SolarProximityState::Combust => "Combust",
        SolarProximityState::UnderBeams => "UnderBeams",
        SolarProximityState::FreeOfSun => "FreeOfSun",
    }
}

fn is_combust_impeded(
    p: MasterPlanet,
    p_lon: f64,
    sun_lon: f64,
    cfg: &MasterOfNativityConfig,
) -> bool {
    if solar_proximity_for(p, p_lon, sun_lon) != SolarProximityState::Combust {
        return false;
    }
    if cfg.chariot_mitigates_combustion {
        let s = sign_of(p_lon);
        let has_exalt = p
            .as_classical()
            .is_some_and(|cp| sign_exaltation_lord(s) == Some(cp));
        if p.owns_sign(s, cfg.allow_modern_planets) || has_exalt {
            return false;
        }
    }
    true
}

#[inline]
fn is_eligible_master(
    p: MasterPlanet,
    policy: LuminaryMasterPolicy,
    allow_modern: bool,
) -> bool {
    match p {
        MasterPlanet::Sun => false,
        MasterPlanet::Moon => policy == LuminaryMasterPolicy::ExcludeSunOnly,
        MasterPlanet::Mercury
        | MasterPlanet::Venus
        | MasterPlanet::Mars
        | MasterPlanet::Jupiter
        | MasterPlanet::Saturn => true,
        MasterPlanet::Uranus | MasterPlanet::Neptune | MasterPlanet::Pluto => allow_modern,
    }
}

fn effective_luminary_policy(cfg: &MasterOfNativityConfig) -> LuminaryMasterPolicy {
    match (cfg.lens, cfg.hellenistic_method) {
        (MasterLens::Hellenistic, HellenisticMasterMethod::ValensBound)
        | (MasterLens::Hellenistic, HellenisticMasterMethod::FirmicusMaternus) => {
            LuminaryMasterPolicy::ExcludeBothLights
        }
        _ => cfg.luminary_policy,
    }
}

fn planet_in_sect_and_hemi(
    p: MasterPlanet,
    p_lon: f64,
    sun_lon: f64,
    asc_deg: f64,
    is_day_chart: bool,
) -> (bool, bool) {
    let Some(cp) = p.as_classical() else {
        return (false, false);
    };
    let oriental = signed_angle_diff_deg(sun_lon, p_lon) < 0.0;
    let p_diurnal = cp.is_diurnal_sect().unwrap_or(oriental);
    let in_sect = p_diurnal == is_day_chart;
    let rejoices_hemi = is_above_horizon(p_lon, asc_deg) == (p_diurnal == is_day_chart);
    (in_sect, rejoices_hemi)
}

fn angularity_rank(wsh: usize) -> u8 {
    match wsh {
        1 | 10 => 4,
        7 | 4 => 3,
        11 | 5 => 2,
        9 | 2 => 1,
        _ => 0,
    }
}

fn tightest_whole_sign_aspect_orb(
    p_lon: f64,
    p_spd: f64,
    target_lon: f64,
) -> Option<(f64, bool)> {
    let delta = sign_delta(sign_of(target_lon), sign_of(p_lon));
    let expected = match delta {
        0 => 0.0,
        2 => 60.0,
        3 => 90.0,
        4 => 120.0,
        6 => 180.0,
        8 => 240.0,
        9 => 270.0,
        10 => 300.0,
        _ => return None,
    };
    let cur_diff = mod_360(p_lon - target_lon);
    let orb_now = shortest_separation_deg(cur_diff, expected);
    let next_diff = mod_360((p_lon + p_spd * 0.05) - target_lon);
    let orb_next = shortest_separation_deg(next_diff, expected);
    Some((orb_now, orb_next < orb_now))
}

fn parse_planet_name(nm: &str) -> ClassicalPlanet {
    match nm {
        "Sun" => ClassicalPlanet::Sun,
        "Moon" => ClassicalPlanet::Moon,
        "Mercury" => ClassicalPlanet::Mercury,
        "Venus" => ClassicalPlanet::Venus,
        "Mars" => ClassicalPlanet::Mars,
        "Jupiter" => ClassicalPlanet::Jupiter,
        _ => ClassicalPlanet::Saturn,
    }
}

fn swe_lon(jd_ut: f64, ipl: i32) -> f64 {
    let mut xx = [0.0f64; 6];
    let mut err = [0 as c_char; 256];
    unsafe {
        swe_calc_ut(jd_ut, ipl, SEFLG_SWIEPH as i32, xx.as_mut_ptr(), err.as_mut_ptr());
    }
    mod_360(xx[0])
}

pub fn resolve_full_moon_syzygy_lon(
    sun_syz: f64,
    moon_syz: f64,
    syz_asc: f64,
    natal_asc: f64,
    rule: SyzygyFullMoonRule,
) -> PrenatalSyzygyInfo {
    let (chosen, lum, note) = match rule {
        SyzygyFullMoonRule::AboveHorizonAtSyzygy => {
            if is_above_horizon(sun_syz, syz_asc) {
                (sun_syz, ClassicalPlanet::Sun, "Full Moon: Sun above horizon at syzygy".to_string())
            } else {
                (moon_syz, ClassicalPlanet::Moon, "Full Moon: Moon above horizon at syzygy".to_string())
            }
        }
        SyzygyFullMoonRule::AboveHorizonAtBirth => {
            if is_above_horizon(sun_syz, natal_asc) {
                (sun_syz, ClassicalPlanet::Sun, "Full Moon: Sun above natal horizon".to_string())
            } else {
                (moon_syz, ClassicalPlanet::Moon, "Full Moon: Moon above natal horizon".to_string())
            }
        }
        SyzygyFullMoonRule::AlwaysMoon => (
            moon_syz,
            ClassicalPlanet::Moon,
            "Full Moon: always Moon (legacy rule)".to_string(),
        ),
    };
    PrenatalSyzygyInfo {
        kind: "Full Moon".into(),
        active_lon: mod_360(chosen),
        active_luminary: lum,
        sign_name: SIGN_NAMES[sign_of(chosen)].into(),
        rule_note: note,
    }
}

fn find_prenatal_syzygy(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    natal_asc: f64,
    ayanamsa_deg: f64,
    rule: SyzygyFullMoonRule,
) -> PrenatalSyzygyInfo {
    let adj = |deg: f64| -> f64 { mod_360(deg - ayanamsa_deg) };
    let phase = |t: f64| -> f64 { mod_360(swe_lon(t, SE_MOON as i32) - swe_lon(t, SE_SUN as i32)) };
    let mut syz_jd = jd_ut - 14.0;
    let mut is_full = false;
    let mut found = false;

    for step in 0..36 {
        let t1 = jd_ut - (step as f64) * 0.5;
        let t0 = t1 - 0.5;
        let p0 = phase(t0);
        let p1 = phase(t1);
        for target in [0.0, 180.0] {
            let d0 = signed_angle_diff_deg(target, p0);
            let d1 = signed_angle_diff_deg(target, p1);
            if d0.abs() < 90.0 && d1.abs() < 90.0 && d0 <= 0.0 && d1 >= 0.0 {
                if let Some(root) = brent_root_angle_offset(t0, 0.0, 0.5, 1e-6, 24, |t| {
                    signed_angle_diff_deg(target, phase(t))
                }) {
                    if root <= jd_ut {
                        syz_jd = root;
                        is_full = target == 180.0;
                        found = true;
                        break;
                    }
                }
            }
        }
        if found {
            break;
        }
    }

    let sun_syz = adj(swe_lon(syz_jd, SE_SUN as i32));
    let moon_syz = adj(swe_lon(syz_jd, SE_MOON as i32));
    if !is_full && found {
        return PrenatalSyzygyInfo {
            kind: "New Moon".into(),
            active_lon: sun_syz,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: SIGN_NAMES[sign_of(sun_syz)].into(),
            rule_note: "New Moon: conjunction degree (Sun & Moon)".into(),
        };
    }

    let syz_asc = {
        let mut cusps = [0.0f64; 13];
        let mut ascmc = [0.0f64; 10];
        let mut cspd = [0.0f64; 13];
        let mut aspd = [0.0f64; 10];
        let mut serr = [0 as c_char; 256];
        let rc = unsafe {
            swe_houses_ex2(
                syz_jd,
                0,
                lat,
                lon,
                'W' as i32,
                cusps.as_mut_ptr(),
                ascmc.as_mut_ptr(),
                cspd.as_mut_ptr(),
                aspd.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc >= 0 && ascmc[0].is_finite() { adj(ascmc[0]) } else { natal_asc }
    };
    if !found {
        is_full = shortest_separation_deg(sun_syz, moon_syz) > 90.0;
    }
    if is_full {
        resolve_full_moon_syzygy_lon(sun_syz, moon_syz, syz_asc, natal_asc, rule)
    } else {
        PrenatalSyzygyInfo {
            kind: "New Moon".into(),
            active_lon: moon_syz,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: SIGN_NAMES[sign_of(moon_syz)].into(),
            rule_note: "Prenatal syzygy fallback degree".into(),
        }
    }
}

fn compute_planetary_day_and_hour(
    jd_ut: f64,
    lat: f64,
    lon: f64,
) -> (ClassicalPlanet, ClassicalPlanet) {
    let conv = RiseSetConvention::UpperLimbApparent;
    let (mut sr_opt, mut ss_opt, mut nsr_opt) = (None, None, None);
    if let RiseTransOutcome::Event { jd_ut: mut sr } =
        compute_rise_set_ut(jd_ut - 1.25, SE_SUN as i32, lat, lon, 0.0, true, conv)
    {
        for _ in 0..3 {
            if let RiseTransOutcome::Event { jd_ut: cand } =
                compute_rise_set_ut(sr + 0.08, SE_SUN as i32, lat, lon, 0.0, true, conv)
            {
                if cand <= jd_ut {
                    sr = cand;
                } else {
                    if let RiseTransOutcome::Event { jd_ut: ss } =
                        compute_rise_set_ut(sr + 0.01, SE_SUN as i32, lat, lon, 0.0, false, conv)
                    {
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

    let lmst_wd = |jd: f64| {
        crate::ops::jd_to_utc(jd + lon / 360.0)
            .weekday()
            .num_days_from_sunday() as usize
    };
    if let (Some(sr), Some(ss), Some(nsr)) = (sr_opt, ss_opt, nsr_opt) {
        let wd = lmst_wd(sr) % 7;
        let day_lord = parse_planet_name(VARA_RULERS[wd]);
        let h_idx = if jd_ut < ss {
            (((jd_ut - sr) / (ss - sr).max(1e-6)) * 12.0).floor().clamp(0.0, 11.0) as usize
        } else {
            12 + (((jd_ut - ss) / (nsr - ss).max(1e-6)) * 12.0).floor().clamp(0.0, 11.0) as usize
        };
        let day_start = CHALDEAN_ORDER.iter().position(|&r| r == VARA_RULERS[wd]).unwrap_or(0);
        let hour_lord = parse_planet_name(CHALDEAN_ORDER[(day_start + h_idx) % 7]);
        (day_lord, hour_lord)
    } else {
        let wd = lmst_wd(jd_ut - 0.25) % 7;
        let day_lord = parse_planet_name(VARA_RULERS[wd]);
        let day_start = CHALDEAN_ORDER.iter().position(|&r| r == VARA_RULERS[wd]).unwrap_or(0);
        let frac_since_0600 = (jd_ut + lon / 360.0 + 0.25).rem_euclid(1.0);
        let h_idx = (frac_since_0600 * 24.0).floor().clamp(0.0, 23.0) as usize;
        let hour_lord = parse_planet_name(CHALDEAN_ORDER[(day_start + h_idx) % 7]);
        (day_lord, hour_lord)
    }
}

fn select_predominator(
    is_day_chart: bool,
    asc_deg: f64,
    sun: f64,
    moon: f64,
    asc_sign: usize,
) -> (String, f64, usize, Vec<String>, String) {
    let sun_h = wsh_of(sun, asc_sign);
    let moon_h = wsh_of(moon, asc_sign);
    let mut steps = Vec::new();
    let (name, lon, house) = if is_day_chart {
        steps.push(format!("Day chart: checking Sun in WSH {sun_h}"));
        if matches!(sun_h, 1 | 10 | 7 | 11) {
            steps.push(format!("Sun in operative house {sun_h} -> Predominator = Sun"));
            ("Sun", sun, sun_h)
        } else if sun_h == 9 {
            if matches!(moon_h, 1 | 10 | 7) && is_above_horizon(moon, asc_deg) {
                steps.push(format!(
                    "Sun in 9th (cadent aphetic), Moon angular above horizon in WSH {moon_h} -> Predominator = Moon"
                ));
                ("Moon", moon, moon_h)
            } else {
                steps.push("Sun in 9th (its Joy) -> Predominator = Sun".into());
                ("Sun", sun, sun_h)
            }
        } else {
            steps.push(format!("Sun in unqualified/cadent house {sun_h}; checking Moon in WSH {moon_h}"));
            if matches!(moon_h, 1 | 10 | 7 | 11 | 9 | 4 | 5) {
                steps.push(format!("Moon qualifies in WSH {moon_h} -> Predominator = Moon"));
                ("Moon", moon, moon_h)
            } else {
                steps.push("Both lights cadent/averse -> Predominator = Ascendant".into());
                ("Ascendant", asc_deg, 1)
            }
        }
    } else {
        steps.push(format!("Night chart: checking Moon in WSH {moon_h}"));
        if matches!(moon_h, 1 | 10 | 7 | 4 | 11 | 5 | 9) {
            steps.push(format!("Moon in operative house {moon_h} -> Predominator = Moon"));
            ("Moon", moon, moon_h)
        } else {
            steps.push(format!("Moon in unqualified/cadent house {moon_h}; checking Sun in WSH {sun_h}"));
            if matches!(sun_h, 1 | 4 | 7 | 5) {
                steps.push(format!("Sun in angular/5th house {sun_h} -> Predominator = Sun"));
                ("Sun", sun, sun_h)
            } else {
                steps.push("Both lights cadent/averse -> Predominator = Ascendant".into());
                ("Ascendant", asc_deg, 1)
            }
        }
    };
    let trace = steps.last().cloned().unwrap_or_default();
    (name.into(), mod_360(lon), house, steps, trace)
}

fn compute_firmicus_dominus(
    moon_lon: f64,
    all_lons: &[f64; 10],
    all_speeds: &[f64; 10],
    sun_lon: f64,
    include_outers: bool,
    cfg: &MasterOfNativityConfig,
) -> (MasterPlanet, String) {
    let m_sign = sign_of(moon_lon);
    let m_deg_in_sign = mod_360(moon_lon) % 30.0;
    let mut best_app: Option<(f64, MasterPlanet)> = None;
    let mut scan_list = vec![
        MasterPlanet::Mercury,
        MasterPlanet::Venus,
        MasterPlanet::Mars,
        MasterPlanet::Jupiter,
        MasterPlanet::Saturn,
    ];
    if include_outers {
        scan_list.extend(MasterPlanet::MODERN_OUTERS);
    }
    for p in scan_list {
        let p_lon = mod_360(all_lons[p.idx()]);
        let delta = sign_delta(m_sign, sign_of(p_lon));
        let target_deg_in_sign = p_lon % 30.0;
        if matches!(delta, 0 | 2 | 3 | 4 | 6 | 8 | 9 | 10)
            && target_deg_in_sign > m_deg_in_sign
            && all_speeds[1] > all_speeds[p.idx()]
        {
            let gap = target_deg_in_sign - m_deg_in_sign;
            if best_app.map_or(true, |(g, _)| gap < g) {
                best_app = Some((gap, p));
            }
        }
    }

    let mut s = (m_sign + 1) % 12;
    let mut skipped = Vec::new();
    for _ in 0..12 {
        let classical_lord = sign_domicile_lord(s);
        if classical_lord == ClassicalPlanet::Moon || classical_lord == ClassicalPlanet::Sun {
            skipped.push(format!("{} ({})", SIGN_NAMES[s], classical_lord.name()));
            s = (s + 1) % 12;
            continue;
        }
        let cl = MasterPlanet::from_classical(classical_lord);
        let mut chosen = cl;
        let mut co_ruler_note = "";
        if include_outers {
            if let Some(mod_lord) = modern_co_domicile_lord(s) {
                let cl_lon = mod_360(all_lons[cl.idx()]);
                let ml_lon = mod_360(all_lons[mod_lord.idx()]);
                let cl_impeded = is_combust_impeded(cl, cl_lon, sun_lon, cfg)
                    || !witnesses_whole_sign(sign_of(cl_lon), m_sign);
                let ml_ready = witnesses_whole_sign(sign_of(ml_lon), m_sign)
                    && !is_combust_impeded(mod_lord, ml_lon, sun_lon, cfg);
                if cl_impeded && ml_ready {
                    chosen = mod_lord;
                    co_ruler_note = " (Modern outer co-ruler)";
                }
            }
        }
        let app_note = best_app
            .map(|(g, ap)| {
                let outer_tag = if ap.is_modern_outer() {
                    " (Modern outer)"
                } else {
                    ""
                };
                format!("; Moon also applies to {}{} in {:.1}°", ap.name(), outer_tag, g)
            })
            .unwrap_or_default();
        let skip_note = if skipped.is_empty() {
            String::new()
        } else {
            format!(" after skipping {}", skipped.join(" -> "))
        };
        let trace = format!(
            "Firmicus Mathesis IV.19: Moon in {} -> next 5-planet sign {}{} -> {}{}{}",
            SIGN_NAMES[m_sign], SIGN_NAMES[s], skip_note, chosen.name(), co_ruler_note, app_note
        );
        return (chosen, trace);
    }
    (MasterPlanet::Saturn, "Firmicus fallback".into())
}

#[allow(clippy::too_many_arguments)]
fn select_oikodespotes(
    method: HellenisticMasterMethod,
    policy: LuminaryMasterPolicy,
    include_outers: bool,
    pred_name: &str,
    pred_lon: f64,
    is_day_chart: bool,
    asc_deg: f64,
    all_lons: &[f64; 10],
    all_speeds: &[f64; 10],
    firmicus_dominus: MasterPlanet,
    firmicus_trace: &str,
    cfg: &MasterOfNativityConfig,
    disq: &mut Vec<DisqualificationRecord>,
) -> (MasterPlanet, ClassicalPlanet, String) {
    let pred_sign = sign_of(pred_lon);
    let sun_lon = mod_360(all_lons[0]);
    let asc_sign = sign_of(asc_deg);
    let pred_bound_egypt = bounds_ruler(pred_lon, BoundsProfile::Egyptian);
    let pred_bound_cfg = bounds_ruler(pred_lon, cfg.bounds);

    if method == HellenisticMasterMethod::FirmicusMaternus {
        return (firmicus_dominus, pred_bound_egypt, firmicus_trace.to_string());
    }

    let eff_policy = match method {
        HellenisticMasterMethod::ValensBound => LuminaryMasterPolicy::ExcludeBothLights,
        _ => policy,
    };

    let eff_bound = if method == HellenisticMasterMethod::ValensBound {
        pred_bound_egypt
    } else {
        pred_bound_cfg
    };

    let check_candidate = |p: MasterPlanet,
                           role: &str,
                           disq_log: &mut Vec<DisqualificationRecord>|
     -> bool {
        if p == MasterPlanet::Sun {
            disq_log.push(DisqualificationRecord {
                planet: p,
                role: role.into(),
                reason: "Sun cannot be Master of the Nativity (Sovereign Light/Predominator, owns no bounds, cannot witness itself)".into(),
            });
            return false;
        }
        if pred_name == "Moon" && p == MasterPlanet::Moon {
            disq_log.push(DisqualificationRecord {
                planet: p,
                role: role.into(),
                reason: "Moon cannot be Oikodespotes of itself".into(),
            });
            return false;
        }
        if !is_eligible_master(p, eff_policy, include_outers) {
            disq_log.push(DisqualificationRecord {
                planet: p,
                role: role.into(),
                reason: format!("{} excluded under 5-planet rule", p.name()),
            });
            return false;
        }
        let p_lon = mod_360(all_lons[p.idx()]);
        let p_sign = sign_of(p_lon);
        if !witnesses_whole_sign(p_sign, pred_sign) {
            let step = sign_delta(pred_sign, p_sign) + 1;
            disq_log.push(DisqualificationRecord {
                planet: p,
                role: role.into(),
                reason: format!(
                    "{} in {} is whole-sign averse (house {step} from Predominator in {})",
                    p.name(),
                    SIGN_NAMES[p_sign],
                    SIGN_NAMES[pred_sign]
                ),
            });
            return false;
        }
        if is_combust_impeded(p, p_lon, sun_lon, cfg) {
            let sep = shortest_separation_deg(p_lon, sun_lon);
            disq_log.push(DisqualificationRecord {
                planet: p,
                role: role.into(),
                reason: format!("{} is combust ({sep:.1}° from Sun)", p.name()),
            });
            return false;
        }
        true
    };

    let mut tested = Vec::<(MasterPlanet, &str)>::new();
    let cl_dom = MasterPlanet::from_classical(sign_domicile_lord(pred_sign));
    if method == HellenisticMasterMethod::ValensBound {
        tested.push((MasterPlanet::from_classical(pred_bound_egypt), "Valens Bound Master (Predominator)"));
        tested.push((cl_dom, "Predominator Domicile"));
        if include_outers {
            if let Some(mod_dom) = modern_co_domicile_lord(pred_sign) {
                tested.push((mod_dom, "Modern Co-Domicile (Predominator)"));
            }
        }
    } else {
        tested.push((cl_dom, "Predominator Domicile"));
        if include_outers {
            if let Some(mod_dom) = modern_co_domicile_lord(pred_sign) {
                tested.push((mod_dom, "Modern Co-Domicile (Predominator)"));
            }
        }
        tested.push((MasterPlanet::from_classical(pred_bound_cfg), "Co-Master Bound (Predominator)"));
    }
    if let Some(ex) = sign_exaltation_lord(pred_sign) {
        tested.push((MasterPlanet::from_classical(ex), "Predominator Exaltation"));
    }
    let t = triplicity_lords(pred_sign, cfg.triplicity);
    let mut ordered_t = if is_day_chart { vec![t.0, t.1] } else { vec![t.1, t.0] };
    if let Some(tp) = t.2 {
        ordered_t.push(tp);
    }
    let mut seen_t = Vec::new();
    for tl in ordered_t {
        if !seen_t.contains(&tl) {
            seen_t.push(tl);
            tested.push((MasterPlanet::from_classical(tl), "Predominator Triplicity (in sect order)"));
        }
    }
    tested.push((MasterPlanet::from_classical(face_lord(pred_lon)), "Predominator Face/Decan"));

    for (cand, role) in tested {
        if check_candidate(cand, role, disq) {
            let basis = format!(
                "{role} of {} ({}) -> {}",
                pred_name,
                SIGN_NAMES[pred_sign],
                cand.name()
            );
            return (cand, eff_bound, basis);
        }
    }

    // Tier 6: Strongest witnessing, non-combust eligible planet by Ptolemaic aspect & condition.
    let iter_planets: &[MasterPlanet] = if include_outers {
        &MasterPlanet::ALL
    } else {
        &MasterPlanet::CLASSICAL
    };
    let mut pool = Vec::new();
    for &p in iter_planets {
        if !is_eligible_master(p, eff_policy, include_outers) {
            continue;
        }
        if (pred_name == "Moon" && p == MasterPlanet::Moon)
            || (pred_name == "Sun" && p == MasterPlanet::Sun)
        {
            continue;
        }
        let p_lon = mod_360(all_lons[p.idx()]);
        let p_sign = sign_of(p_lon);
        if !witnesses_whole_sign(p_sign, pred_sign) || is_combust_impeded(p, p_lon, sun_lon, cfg) {
            continue;
        }
        let (orb, applying) = tightest_whole_sign_aspect_orb(p_lon, all_speeds[p.idx()], pred_lon)
            .unwrap_or((30.0, false));
        let p_wsh = wsh_of(p_lon, asc_sign);
        let ang = angularity_rank(p_wsh);
        let (in_sect, rejoices) =
            planet_in_sect_and_hemi(p, p_lon, sun_lon, asc_deg, is_day_chart);
        let prox = solar_proximity_for(p, p_lon, sun_lon);
        let vis_tier: u8 = match prox {
            SolarProximityState::Cazimi => 3,
            SolarProximityState::FreeOfSun => 2,
            SolarProximityState::UnderBeams => 1,
            _ => 0,
        };
        let own_exalt = p
            .as_classical()
            .is_some_and(|cp| sign_exaltation_lord(p_sign) == Some(cp));
        let own_dignity: u8 = (if p.owns_sign(p_sign, include_outers) { 2 } else { 0 })
            + (if own_exalt { 1 } else { 0 });
        pool.push((
            p,
            applying,
            orb,
            ang,
            in_sect,
            rejoices,
            vis_tier,
            own_dignity,
            !p.is_modern_outer(),
        ));
    }
    pool.sort_by(|a, b| {
        b.1.cmp(&a.1)
            .then_with(|| a.2.total_cmp(&b.2))
            .then_with(|| b.3.cmp(&a.3))
            .then_with(|| b.4.cmp(&a.4))
            .then_with(|| b.5.cmp(&a.5))
            .then_with(|| b.6.cmp(&a.6))
            .then_with(|| b.7.cmp(&a.7))
            .then_with(|| b.8.cmp(&a.8))
    });
    if let Some(best) = pool.first() {
        let basis = format!(
            "Witnessing planet transfer (aspect to {pred_name} in {}, orb {:.1}°{}) -> {}",
            SIGN_NAMES[pred_sign],
            best.2,
            if best.1 { ", applying" } else { "" },
            best.0.name()
        );
        return (best.0, eff_bound, basis);
    }

    // Tier 7: Universal classical Valens fallback — Bound Lord is strictly one of the 5 star planets.
    let basis = format!(
        "Valens Bound fallback (all stewards averse/combust to {pred_name} in {}) -> {}",
        SIGN_NAMES[pred_sign],
        eff_bound.name()
    );
    (MasterPlanet::from_classical(eff_bound), eff_bound, basis)
}

#[inline]
fn is_substantive_kurios_role(role: &str) -> bool {
    role != "Modern outer"
}

#[allow(clippy::too_many_arguments)]
pub fn evaluate_master_raw_with_outers(
    is_day_chart: bool,
    asc_deg: f64,
    mc_deg: f64,
    planet_lons: &[f64; 7],
    planet_speeds: &[f64; 7],
    planet_quadrant_houses: Option<&[u8; 7]>,
    outer_lons: Option<&[f64; 3]>,
    outer_speeds: Option<&[f64; 3]>,
    outer_quad_houses: Option<&[u8; 3]>,
    syzygy: PrenatalSyzygyInfo,
    day_lord: ClassicalPlanet,
    hour_lord: ClassicalPlanet,
    cfg: &MasterOfNativityConfig,
) -> MasterOfNativityReport {
    let include_outers = cfg.allow_modern_planets && outer_lons.is_some();
    let default_outer_speeds = [
        MasterPlanet::Uranus.mean_speed_deg_per_day(),
        MasterPlanet::Neptune.mean_speed_deg_per_day(),
        MasterPlanet::Pluto.mean_speed_deg_per_day(),
    ];
    let mut all_lons = [0.0f64; 10];
    let mut all_speeds = [0.0f64; 10];
    all_lons[..7].copy_from_slice(planet_lons);
    all_speeds[..7].copy_from_slice(planet_speeds);
    if let Some(ol) = outer_lons {
        all_lons[7..10].copy_from_slice(ol);
        let os = outer_speeds.unwrap_or(&default_outer_speeds);
        all_speeds[7..10].copy_from_slice(os);
    }

    let sun = mod_360(all_lons[0]);
    let moon = mod_360(all_lons[1]);
    let asc = mod_360(asc_deg);
    let mc = mod_360(mc_deg);
    let fortune = if is_day_chart {
        mod_360(asc + moon - sun)
    } else {
        mod_360(asc + sun - moon)
    };
    let san_deg = mod_360(syzygy.active_lon);
    let policy = effective_luminary_policy(cfg);

    let raw_places = [
        ("Sun", sun),
        ("Moon", moon),
        ("Ascendant", asc),
        ("Lot of Fortune", fortune),
        ("Prenatal Syzygy", san_deg),
    ];

    let mut ess_pts = [0i32; 10];
    let mut places = Vec::with_capacity(5);
    let mut ess_checksum = 0i32;

    for (label, plon) in raw_places {
        let s = sign_of(plon);
        let dom = sign_domicile_lord(s);
        let mod_dom = if include_outers {
            modern_co_domicile_lord(s)
        } else {
            None
        };
        let ex = sign_exaltation_lord(s);
        let t_lords = triplicity_lords(s, cfg.triplicity);
        let active_trips: Vec<ClassicalPlanet> = match cfg.almuten_variant {
            AlmutenVariant::IbnEzraSectTriplicity => {
                vec![if is_day_chart { t_lords.0 } else { t_lords.1 }]
            }
            _ => {
                let mut v = vec![t_lords.0];
                if t_lords.1 != t_lords.0 {
                    v.push(t_lords.1);
                }
                if let Some(p) = t_lords.2 && !v.contains(&p) {
                    v.push(p);
                }
                v
            }
        };
        let bnd = bounds_ruler(plon, cfg.bounds);
        let fc = face_lord(plon);

        ess_pts[dom.idx()] += 5;
        ess_checksum += 5;
        if let Some(ml) = mod_dom {
            ess_pts[ml.idx()] += 5;
            ess_checksum += 5;
        }
        if let Some(e) = ex {
            ess_pts[e.idx()] += 4;
            ess_checksum += 4;
        }
        for &tr in &active_trips {
            ess_pts[tr.idx()] += 3;
            ess_checksum += 3;
        }
        ess_pts[bnd.idx()] += 2;
        ess_checksum += 2;
        ess_pts[fc.idx()] += 1;
        ess_checksum += 1;

        places.push(HylegicalPlaceScore {
            name: label.into(),
            lon_deg: plon,
            sign_name: SIGN_NAMES[s].into(),
            domicile: dom,
            modern_co_domicile: mod_dom,
            exaltation: ex,
            triplicities: active_trips,
            bound: bnd,
            face: fc,
        });
    }

    let asc_sign = sign_of(asc);
    let moon_sign = sign_of(moon);
    let mc_sign = sign_of(mc);
    let h_points = |h: usize| -> i32 {
        match cfg.almuten_variant {
            AlmutenVariant::SchoenerMontulmo => match h {
                1 | 10 => 5,
                7 | 4 => 4,
                11 | 5 => 3,
                9 | 2 => 2,
                3 => 1,
                _ => 0,
            },
            _ => match h {
                1 => 12,
                10 => 11,
                7 => 10,
                4 => 9,
                11 => 8,
                5 => 7,
                2 => 6,
                9 => if cfg.swap_8th_9th { 4 } else { 5 },
                8 => if cfg.swap_8th_9th { 5 } else { 4 },
                3 => 3,
                12 => 2,
                _ => 1,
            },
        }
    };

    let iter_planets: &[MasterPlanet] = if include_outers {
        &MasterPlanet::ALL
    } else {
        &MasterPlanet::CLASSICAL
    };
    let mut rows = Vec::with_capacity(iter_planets.len());
    let mut disq = Vec::<DisqualificationRecord>::new();

    for &p in iter_planets {
        let p_lon = mod_360(all_lons[p.idx()]);
        let p_sign = sign_of(p_lon);
        let wsh = wsh_of(p_lon, asc_sign);
        let quad_h_opt = match p.as_classical() {
            Some(cp) => planet_quadrant_houses.map(|q| q[cp.idx()]),
            None => outer_quad_houses.map(|q| q[p.idx() - 7]),
        };
        let score_h = match cfg.almuten_house_mode {
            AlmutenHouseMode::WholeSign => wsh,
            AlmutenHouseMode::ChartCusps => quad_h_opt
                .map(|h| h as usize)
                .filter(|&h| (1..=12).contains(&h))
                .unwrap_or(wsh),
        };
        let hp = h_points(score_h);
        let dp = if cfg.almuten_variant == AlmutenVariant::SchoenerMontulmo || p.is_modern_outer() {
            0
        } else if p == MasterPlanet::from_classical(day_lord) {
            7
        } else {
            0
        };
        let hrp = if cfg.almuten_variant == AlmutenVariant::SchoenerMontulmo || p.is_modern_outer() {
            0
        } else if p == MasterPlanet::from_classical(hour_lord) {
            6
        } else {
            0
        };
        let witnesses = witnesses_whole_sign(p_sign, asc_sign);
        let ess = ess_pts[p.idx()];
        let total = ess + hp + dp + hrp;
        let base_eligible = is_eligible_master(p, policy, include_outers);
        let eligible = if p.is_modern_outer() {
            base_eligible && ess >= 5
        } else {
            base_eligible
        };
        let disq_reason: Option<String> = if p == MasterPlanet::Sun {
            Some("Sun cannot be Master of the Nativity (cosmic Light/Predominator, not Steward)".into())
        } else if p == MasterPlanet::Moon && !base_eligible {
            Some("Moon excluded when 5-planet rule is enabled".into())
        } else if p.is_modern_outer() && ess < 5 {
            Some(format!(
                "{} has {} essential pts on the 5 Hylegical Places (requires >= 5 co-domicile pts)",
                p.name(),
                ess
            ))
        } else {
            None
        };
        if let Some(ref reason) = disq_reason {
            disq.push(DisqualificationRecord {
                planet: p,
                role: "Almuten Master Crown".into(),
                reason: reason.clone(),
            });
        }
        rows.push(AlmutenPlanetRow {
            planet: p,
            essential_pts: ess,
            day_pts: dp,
            hour_pts: hrp,
            house_pts: hp,
            total_pts: total,
            witnesses_asc: witnesses,
            eligible_as_master: eligible,
            disqualification_reason: disq_reason,
        });
    }

    let tie_key = |r: &AlmutenPlanetRow| {
        let p = r.planet;
        let p_lon = mod_360(all_lons[p.idx()]);
        let (in_sect, _) = planet_in_sect_and_hemi(p, p_lon, sun, asc, is_day_chart);
        let not_combust = !is_combust_impeded(p, p_lon, sun, cfg);
        let is_direct = all_speeds[p.idx()] >= 0.0;
        let prefer_classical = !p.is_modern_outer();
        let non_sun_bias = p != MasterPlanet::Sun;
        (
            r.total_pts,
            r.essential_pts,
            r.witnesses_asc,
            not_combust,
            r.house_pts,
            in_sect,
            is_direct,
            prefer_classical,
            non_sun_bias,
        )
    };

    rows.sort_by(|a, b| {
        if cfg.require_witnessing_asc {
            b.witnesses_asc
                .cmp(&a.witnesses_asc)
                .then_with(|| tie_key(b).cmp(&tie_key(a)))
        } else {
            tie_key(b).cmp(&tie_key(a))
        }
    });

    let almuten_raw_leader = rows[0].planet;
    let almuten_winner_row = rows
        .iter()
        .find(|r| {
            r.eligible_as_master && (!cfg.require_witnessing_asc || r.witnesses_asc)
        })
        .or_else(|| rows.iter().find(|r| r.eligible_as_master))
        .expect("five classical planets are always eligible");
    let almuten_winner = almuten_winner_row.planet;
    let almuten_winner_pts = almuten_winner_row.total_pts;

    let (pred_name, pred_lon, pred_house, pred_steps, pred_trace) =
        select_predominator(is_day_chart, asc, sun, moon, asc_sign);
    let pred_dom_lord = sign_domicile_lord(sign_of(pred_lon));

    let (firmicus_dominus, firmicus_trace) =
        compute_firmicus_dominus(moon, &all_lons, &all_speeds, sun, include_outers, cfg);

    let (oikodespotes_winner, oikodespotes_bound, oikodespotes_basis) = select_oikodespotes(
        cfg.hellenistic_method,
        policy,
        include_outers,
        &pred_name,
        pred_lon,
        is_day_chart,
        asc,
        &all_lons,
        &all_speeds,
        firmicus_dominus,
        &firmicus_trace,
        cfg,
        &mut disq,
    );

    let asc_bound_lord = MasterPlanet::from_classical(bounds_ruler(asc, cfg.bounds));
    let asc_lord = sign_domicile_lord(asc_sign);
    let asc_lord_mp = MasterPlanet::from_classical(asc_lord);
    let moon_lord = MasterPlanet::from_classical(sign_domicile_lord(moon_sign));
    let mc_lord = MasterPlanet::from_classical(sign_domicile_lord(mc_sign));
    let fortune_sign = sign_of(fortune);
    let san_sign = sign_of(san_deg);
    let fortune_lord = MasterPlanet::from_classical(sign_domicile_lord(fortune_sign));
    let san_lord = MasterPlanet::from_classical(sign_domicile_lord(san_sign));

    let kurios_candidates: Vec<KuriosCandidate> = iter_planets
        .iter()
        .copied()
        .map(|p| {
            let p_lon = mod_360(all_lons[p.idx()]);
            let p_sign = sign_of(p_lon);
            let wsh = wsh_of(p_lon, asc_sign);
            let mut roles = Vec::new();
            if wsh == 1 { roles.push("Planet in 1st (ASC)".into()); }
            if asc_lord_mp == p || (include_outers && modern_co_domicile_lord(asc_sign) == Some(p)) {
                roles.push(if p.is_modern_outer() { "Asc Co-Lord".into() } else { "Asc Lord".into() });
            }
            if asc_bound_lord == p { roles.push("Asc Bound Lord".into()); }
            if moon_lord == p || (include_outers && modern_co_domicile_lord(moon_sign) == Some(p)) {
                roles.push(if p.is_modern_outer() { "Moon Co-Lord".into() } else { "Moon Lord".into() });
            }
            if wsh == 10 || p_sign == mc_sign { roles.push("Planet in 10th (MC)".into()); }
            if mc_lord == p || (include_outers && modern_co_domicile_lord(mc_sign) == Some(p)) {
                roles.push(if p.is_modern_outer() { "MC Co-Lord".into() } else { "MC Lord".into() });
            }
            if fortune_lord == p || (include_outers && modern_co_domicile_lord(fortune_sign) == Some(p)) {
                roles.push(if p.is_modern_outer() { "Fortune Co-Lord".into() } else { "Fortune Lord".into() });
            }
            if san_lord == p || (include_outers && modern_co_domicile_lord(san_sign) == Some(p)) {
                roles.push(if p.is_modern_outer() { "Syzygy Co-Lord".into() } else { "Syzygy Lord".into() });
            }
            if oikodespotes_winner == p { roles.push("Oikodespotes".into()); }
            if p.is_modern_outer() {
                let station = all_speeds[p.idx()].abs() < 0.05 * p.mean_speed_deg_per_day();
                if station {
                    roles.push("Station (Modern outer)".into());
                }
            } else if matches!(
                p,
                MasterPlanet::Mercury
                    | MasterPlanet::Venus
                    | MasterPlanet::Mars
                    | MasterPlanet::Jupiter
                    | MasterPlanet::Saturn
            ) {
                let sep = shortest_separation_deg(p_lon, sun);
                let station = all_speeds[p.idx()].abs() < 0.05 * p.mean_speed_deg_per_day();
                if station || (12.0..=20.0).contains(&sep) {
                    roles.push("Heliacal Phase / Station".into());
                }
            }
            let w_asc = witnesses_whole_sign(p_sign, asc_sign);
            let w_moon = witnesses_whole_sign(p_sign, moon_sign);
            let prox = solar_proximity_for(p, p_lon, sun);
            let (in_sect, _) = planet_in_sect_and_hemi(p, p_lon, sun, asc, is_day_chart);
            let ang = match wsh {
                1 | 4 | 7 | 10 => "Angular",
                2 | 5 | 8 | 11 => "Succedent",
                _ => "Cadent",
            }
            .into();
            KuriosCandidate {
                planet: p,
                roles,
                house_angularity: ang,
                witnesses_asc_or_moon: w_asc || w_moon,
                dignity_hits: ess_pts[p.idx()],
                eligible_as_kurios: is_eligible_master(p, policy, include_outers),
                witnesses_asc: w_asc,
                witnesses_moon: w_moon,
                solar_proximity: solar_proximity_label(prox).into(),
                in_sect,
            }
        })
        .collect();

    let kurios_winner = kurios_candidates
        .iter()
        .filter(|c| {
            c.eligible_as_kurios && c.roles.iter().any(|r| is_substantive_kurios_role(r))
        })
        .max_by(|a, b| {
            let score = |c: &KuriosCandidate| {
                let p_lon = mod_360(all_lons[c.planet.idx()]);
                let p_sign = sign_of(p_lon);
                let wsh = wsh_of(p_lon, asc_sign);
                let not_combust = !is_combust_impeded(c.planet, p_lon, sun, cfg);
                let ang = angularity_rank(wsh);
                let vis: u8 = match solar_proximity_for(c.planet, p_lon, sun) {
                    SolarProximityState::Cazimi => 3,
                    SolarProximityState::FreeOfSun => 2,
                    SolarProximityState::UnderBeams => 1,
                    _ => 0,
                };
                let sect_dig: i32 = (if c.in_sect { 1 } else { 0 })
                    + (if c.planet.owns_sign(p_sign, include_outers) { 1 } else { 0 });
                let is_direct = all_speeds[c.planet.idx()] >= 0.0;
                let sub_roles = c
                    .roles
                    .iter()
                    .filter(|r| is_substantive_kurios_role(r))
                    .count();
                (
                    not_combust,
                    ang,
                    c.witnesses_asc,
                    vis,
                    sub_roles,
                    sect_dig,
                    is_direct,
                    !c.planet.is_modern_outer(),
                    c.dignity_hits,
                )
            };
            score(a).cmp(&score(b))
        })
        .map(|c| c.planet)
        .unwrap_or(oikodespotes_winner);

    let (master_planet, master_basis, headline_badge) = match cfg.lens {
        MasterLens::Hellenistic => (
            oikodespotes_winner,
            oikodespotes_basis.clone(),
            format!(
                "Oikodespotes: {} (Bound: {})",
                oikodespotes_winner.name(),
                oikodespotes_bound.name()
            ),
        ),
        MasterLens::Medieval => {
            let raw_note = if almuten_raw_leader != almuten_winner {
                format!(
                    " (raw tally led by {} — {} excluded)",
                    almuten_raw_leader.name(),
                    almuten_raw_leader.name()
                )
            } else {
                String::new()
            };
            (
                almuten_winner,
                format!("Almuten Figuris: {almuten_winner_pts} pts{raw_note}"),
                format!("Almuten Figuris: {} ({almuten_winner_pts} pts)", almuten_winner.name()),
            )
        }
        MasterLens::Modern | MasterLens::Vedic | MasterLens::Astronomy => (
            oikodespotes_winner,
            format!("Traditional Steward: {}", oikodespotes_winner.name()),
            match cfg.lens {
                MasterLens::Modern => format!("Chart Ruler: {}", asc_lord.name()),
                MasterLens::Vedic => format!("Lagnesha: {}", asc_lord.name()),
                _ => "Astronomical Telemetry".into(),
            },
        ),
    };

    debug_assert_ne!(master_planet, MasterPlanet::Sun);
    debug_assert_ne!(oikodespotes_winner, MasterPlanet::Sun);
    debug_assert_ne!(almuten_winner, MasterPlanet::Sun);
    debug_assert_ne!(kurios_winner, MasterPlanet::Sun);
    debug_assert_ne!(firmicus_dominus, MasterPlanet::Sun);

    MasterOfNativityReport {
        lens: cfg.lens,
        variant: cfg.almuten_variant,
        allow_modern_planets: include_outers,
        headline_badge,
        master_planet,
        master_basis,
        hellenistic_method: cfg.hellenistic_method,
        luminary_policy: policy,
        almuten_winner,
        almuten_raw_leader,
        almuten_rows: rows,
        hylegical_places: places,
        essential_checksum: ess_checksum,
        prenatal_syzygy: syzygy,
        day_lord,
        hour_lord,
        predominator_name: pred_name,
        predominator_lon: pred_lon,
        predominator_sign: SIGN_NAMES[sign_of(pred_lon)].into(),
        predominator_house: pred_house,
        predominator_steps: pred_steps,
        predominator_trace: pred_trace,
        predominator_domicile_lord: pred_dom_lord,
        oikodespotes_winner,
        oikodespotes_basis,
        oikodespotes_domicile: oikodespotes_winner,
        oikodespotes_bound,
        firmicus_dominus,
        firmicus_trace,
        kurios_winner,
        kurios_candidates,
        disqualifications: disq,
        chart_ruler: asc_lord,
    }
}

#[allow(clippy::too_many_arguments)]
pub fn evaluate_master_raw_full(
    is_day_chart: bool,
    asc_deg: f64,
    mc_deg: f64,
    planet_lons: &[f64; 7],
    planet_speeds: &[f64; 7],
    planet_quadrant_houses: Option<&[u8; 7]>,
    syzygy: PrenatalSyzygyInfo,
    day_lord: ClassicalPlanet,
    hour_lord: ClassicalPlanet,
    cfg: &MasterOfNativityConfig,
) -> MasterOfNativityReport {
    evaluate_master_raw_with_outers(
        is_day_chart,
        asc_deg,
        mc_deg,
        planet_lons,
        planet_speeds,
        planet_quadrant_houses,
        None,
        None,
        None,
        syzygy,
        day_lord,
        hour_lord,
        cfg,
    )
}

/// Convenience entry point preserved for direct unit vectors without custom speeds or MC.
#[allow(clippy::too_many_arguments)]
pub fn evaluate_master_raw(
    is_day_chart: bool,
    asc_deg: f64,
    planet_lons: &[f64; 7],
    san_deg: f64,
    day_lord: ClassicalPlanet,
    hour_lord: ClassicalPlanet,
    cfg: &MasterOfNativityConfig,
) -> MasterOfNativityReport {
    let default_speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
    let san_info = PrenatalSyzygyInfo {
        kind: "Syzygy".into(),
        active_lon: mod_360(san_deg),
        active_luminary: ClassicalPlanet::Moon,
        sign_name: SIGN_NAMES[sign_of(san_deg)].into(),
        rule_note: "Provided prenatal syzygy degree".into(),
    };
    evaluate_master_raw_with_outers(
        is_day_chart,
        asc_deg,
        mod_360(asc_deg + 270.0),
        planet_lons,
        &default_speeds,
        None,
        None,
        None,
        None,
        san_info,
        day_lord,
        hour_lord,
        cfg,
    )
}

pub fn evaluate_master_of_nativity(
    analysis: &FullChartAnalysis,
    cfg: &MasterOfNativityConfig,
) -> Result<MasterOfNativityReport, String> {
    let mut lons = [0.0f64; 7];
    let mut speeds = [0.0f64; 7];
    let mut quad_houses = [1u8; 7];
    for p in ClassicalPlanet::ALL {
        let row = analysis
            .planets
            .iter()
            .find(|b| b.name.eq_ignore_ascii_case(p.name()))
            .ok_or_else(|| format!("Missing {} for Master of the Nativity", p.name()))?;
        lons[p.idx()] = mod_360(row.lon);
        speeds[p.idx()] = row.speed_lon;
        quad_houses[p.idx()] = row.house;
    }

    let (outer_lons, outer_speeds, outer_quads) = if cfg.allow_modern_planets {
        let asc_sign = sign_of(analysis.asc);
        let outer_defs = [
            ("Uranus", SE_URANUS as i32),
            ("Neptune", SE_NEPTUNE as i32),
            ("Pluto", SE_PLUTO as i32),
        ];
        let mut ol = [0.0f64; 3];
        let mut os = [0.0f64; 3];
        let mut oq = [1u8; 3];
        for (i, (nm, ipl)) in outer_defs.into_iter().enumerate() {
            if let Some(row) = analysis
                .planets
                .iter()
                .find(|b| b.name.eq_ignore_ascii_case(nm))
            {
                ol[i] = mod_360(row.lon);
                os[i] = row.speed_lon;
                oq[i] = row.house;
            } else {
                let mut xx = [0.0f64; 6];
                let mut err = [0 as c_char; 256];
                unsafe {
                    swe_calc_ut(
                        analysis.jd_ut,
                        ipl,
                        (SEFLG_SWIEPH | SEFLG_SPEED) as i32,
                        xx.as_mut_ptr(),
                        err.as_mut_ptr(),
                    );
                }
                let lon = mod_360(xx[0] - analysis.ayanamsa_deg);
                ol[i] = lon;
                os[i] = xx[3];
                oq[i] = wsh_of(lon, asc_sign) as u8;
            }
        }
        (Some(ol), Some(os), Some(oq))
    } else {
        (None, None, None)
    };

    let syzygy = find_prenatal_syzygy(
        analysis.jd_ut,
        analysis.lat,
        analysis.lon,
        analysis.asc,
        analysis.ayanamsa_deg,
        cfg.syzygy_full_moon_rule,
    );
    let (day_lord, hour_lord) =
        compute_planetary_day_and_hour(analysis.jd_ut, analysis.lat, analysis.lon);
    Ok(evaluate_master_raw_with_outers(
        analysis.is_day_chart,
        analysis.asc,
        analysis.mc,
        &lons,
        &speeds,
        Some(&quad_houses),
        outer_lons.as_ref(),
        outer_speeds.as_ref(),
        outer_quads.as_ref(),
        syzygy,
        day_lord,
        hour_lord,
        cfg,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn max_solar_dominance_day_leo_mc_never_crowns_sun() {
        // Test 1: Day Chart, Sunday Sunrise, Sun+Moon+SAN ALL in Leo at true MC (15° Sco ASC).
        let planet_lons = [
            135.0, // Sun 15° Leo (WSH 10)
            138.0, // Moon 18° Leo (combust, WSH 10)
            140.0, // Mercury 20° Leo (combust, WSH 10)
            105.0, // Venus 15° Can (WSH 9, averse to Leo)
            165.0, // Mars 15° Vir (WSH 11, averse to Leo)
            255.0, // Jupiter 15° Sag (WSH 2, trine Leo)
            195.0, // Saturn 15° Lib (WSH 12, sextile Leo)
        ];
        let speeds = [0.98, 13.0, 1.1, 1.0, 0.5, 0.08, 0.03];
        let san = PrenatalSyzygyInfo {
            kind: "New Moon".into(),
            active_lon: 132.0, // 12° Leo
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Leo".into(),
            rule_note: "New Moon".into(),
        };

        // Hellenistic Porphyry/Antiochus: Domicile Sun DISQUALIFIED -> Tier 2 Bound Co-Master of 15° Leo = Saturn
        let hell = evaluate_master_raw_full(
            true,
            225.0,
            135.0,
            &planet_lons,
            &speeds,
            None,
            san.clone(),
            ClassicalPlanet::Sun,
            ClassicalPlanet::Sun,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                ..Default::default()
            },
        );
        assert_ne!(hell.master_planet, ClassicalPlanet::Sun);
        assert_eq!(hell.predominator_name, "Sun");
        assert_eq!(hell.oikodespotes_winner, ClassicalPlanet::Saturn);
        assert_eq!(hell.master_planet, ClassicalPlanet::Saturn);
        assert_eq!(hell.firmicus_dominus, ClassicalPlanet::Mercury);
        assert_eq!(hell.kurios_winner, ClassicalPlanet::Mars);
        assert!(hell.disqualifications.iter().any(|d| d.planet == ClassicalPlanet::Sun));

        // Medieval Ibn Ezra: Sun tops raw statistical points, yet Master Crown goes to highest eligible (Mars).
        let med = evaluate_master_raw_full(
            true,
            225.0,
            135.0,
            &planet_lons,
            &speeds,
            None,
            san,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Sun,
            &MasterOfNativityConfig {
                lens: MasterLens::Medieval,
                ..Default::default()
            },
        );
        assert_eq!(med.almuten_raw_leader, ClassicalPlanet::Sun);
        assert_ne!(med.almuten_winner, ClassicalPlanet::Sun);
        assert_eq!(med.almuten_winner, ClassicalPlanet::Mars);
        assert_eq!(med.master_planet, ClassicalPlanet::Mars);
    }

    #[test]
    fn exalted_aries_sun_averse_mars_combust_mercury_transfers_to_jupiter() {
        // Test 2: Day chart, 10° Ari ASC, Sun 19° Ari, Mars 15° Vir (averse), Mercury 18° Ari (combust),
        // Exaltation (Sun) & Day Trip (Sun) disqualified -> Night Triplicity Jupiter (15° Leo, trine Ari).
        let planet_lons = [
            19.0,  // Sun 19° Ari
            250.0, // Moon 10° Sag
            18.0,  // Mercury 18° Ari (Egyptian bound lord of 19° Ari, 1° combust)
            345.0, // Venus 15° Pis
            165.0, // Mars 15° Vir (WSH 6, averse to Ari)
            135.0, // Jupiter 15° Leo (WSH 5, trine Ari)
            310.0, // Saturn 10° Aqu
        ];
        let rep = evaluate_master_raw(
            true,
            10.0,
            &planet_lons,
            19.0,
            ClassicalPlanet::Mars,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                ..Default::default()
            },
        );
        assert_eq!(rep.predominator_name, "Sun");
        assert_eq!(rep.oikodespotes_winner, ClassicalPlanet::Jupiter);
        assert_eq!(rep.master_planet, ClassicalPlanet::Jupiter);
        assert!(rep.disqualifications.iter().any(|d| d.planet == ClassicalPlanet::Mars));
        assert!(rep.disqualifications.iter().any(|d| d.planet == ClassicalPlanet::Mercury));
        assert!(rep.disqualifications.iter().any(|d| d.planet == ClassicalPlanet::Sun));
    }

    #[test]
    fn day_sun_in_12th_moon_in_10th_leo_rising_picks_moon_domicile_venus() {
        // Test 3: Leo rising (135°), Sun in 12th (100° Can) disqualified -> Moon angular in 10th (45° Tau)
        // -> Domicile Venus at 165° Vir (trine Tau, FreeOfSun).
        let planet_lons = [100.0, 45.0, 120.0, 165.0, 210.0, 255.0, 300.0];
        let rep = evaluate_master_raw(
            true,
            135.0,
            &planet_lons,
            45.0,
            ClassicalPlanet::Venus,
            ClassicalPlanet::Venus,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                ..Default::default()
            },
        );
        assert_eq!(rep.chart_ruler, ClassicalPlanet::Sun);
        assert_eq!(rep.predominator_name, "Moon");
        assert_eq!(rep.oikodespotes_winner, ClassicalPlanet::Venus);
        assert_ne!(rep.master_planet, ClassicalPlanet::Sun);
    }

    #[test]
    fn night_chart_both_lights_in_6th_leo_rising_picks_bound_saturn() {
        // Test 4: Night chart, 15° Leo rising (135°), Sun 10° Cap & Moon 20° Cap (both 6th WSH).
        // Predominator = Ascendant (15° Leo); Domicile Sun disqualified -> Bound Saturn (10° Aqu opposes Leo).
        let planet_lons = [280.0, 290.0, 250.0, 220.0, 190.0, 30.0, 310.0];
        let rep = evaluate_master_raw(
            false,
            135.0,
            &planet_lons,
            290.0,
            ClassicalPlanet::Saturn,
            ClassicalPlanet::Mercury,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                ..Default::default()
            },
        );
        assert_eq!(rep.predominator_name, "Ascendant");
        assert_eq!(rep.oikodespotes_winner, ClassicalPlanet::Saturn);
        assert_eq!(rep.master_planet, ClassicalPlanet::Saturn);
    }

    #[test]
    fn firmicus_maternus_skips_both_cancer_moon_and_leo_sun() {
        // Test 5: Moon at 25° Gemini (85°) -> next signs Cancer (Moon) and Leo (Sun) both skipped -> Virgo (Mercury).
        let planet_lons = [135.0, 85.0, 165.0, 195.0, 10.0, 255.0, 310.0];
        let rep = evaluate_master_raw(
            true,
            135.0,
            &planet_lons,
            85.0,
            ClassicalPlanet::Mercury,
            ClassicalPlanet::Mercury,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                hellenistic_method: HellenisticMasterMethod::FirmicusMaternus,
                ..Default::default()
            },
        );
        assert_eq!(rep.firmicus_dominus, ClassicalPlanet::Mercury);
        assert_eq!(rep.oikodespotes_winner, ClassicalPlanet::Mercury);
        assert_eq!(rep.luminary_policy, LuminaryMasterPolicy::ExcludeBothLights);
    }

    #[test]
    fn prenatal_full_moon_picks_luminary_above_horizon_at_syzygy() {
        // Test 6: Full Moon Sun 10° Leo (130°) / Moon 10° Aqu (310°).
        // Case A: syz_asc = 10° Sco (220°) -> relative angle to 130° = 270° (MC, above horizon!) -> Sun degree 130°.
        let a = resolve_full_moon_syzygy_lon(130.0, 310.0, 220.0, 0.0, SyzygyFullMoonRule::AboveHorizonAtSyzygy);
        assert_eq!(a.active_luminary, ClassicalPlanet::Sun);
        assert!((a.active_lon - 130.0).abs() < 1e-6);

        // Case B: syz_asc = 10° Tau (40°) -> Sun 130° is below (rel=90°, IC), Moon 310° is above (rel=270°, MC!) -> Moon 310°.
        let b = resolve_full_moon_syzygy_lon(130.0, 310.0, 40.0, 0.0, SyzygyFullMoonRule::AboveHorizonAtSyzygy);
        assert_eq!(b.active_luminary, ClassicalPlanet::Moon);
        assert!((b.active_lon - 310.0).abs() < 1e-6);
    }

    #[test]
    fn ibn_ezra_worked_fixture_matches_doc_spec_exact() {
        // Test 7: Original worked fixture from MASTER_OF_THE_NATIVITY.md §5 (Day, Sun +7, Jupiter +6, ASC = 135° Leo).
        let planet_lons = [40.0, 95.0, 22.0, 355.0, 312.0, 108.0, 190.0];
        let rep = evaluate_master_raw(
            true,
            135.0,
            &planet_lons,
            35.5,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig::default(),
        );
        assert_eq!(rep.essential_checksum, 101);
        assert_eq!(rep.almuten_winner, ClassicalPlanet::Venus);
        assert_eq!(rep.almuten_raw_leader, ClassicalPlanet::Venus);
        assert_eq!(rep.master_planet, ClassicalPlanet::Venus);
        let row = |p: ClassicalPlanet| rep.almuten_rows.iter().find(|r| r.planet == p).unwrap();
        assert_eq!(row(ClassicalPlanet::Venus).total_pts, 31);
        assert_eq!(row(ClassicalPlanet::Sun).total_pts, 26);
        assert_eq!(row(ClassicalPlanet::Moon).total_pts, 25);
        assert_eq!(row(ClassicalPlanet::Mars).total_pts, 21);

        let sect = evaluate_master_raw(
            true,
            135.0,
            &planet_lons,
            35.5,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                almuten_variant: AlmutenVariant::IbnEzraSectTriplicity,
                ..Default::default()
            },
        );
        assert_eq!(sect.almuten_winner, ClassicalPlanet::Venus);
        assert_eq!(sect.almuten_rows.iter().find(|r| r.planet == ClassicalPlanet::Moon).unwrap().total_pts, 16);
        assert_eq!(sect.almuten_rows.iter().find(|r| r.planet == ClassicalPlanet::Mars).unwrap().total_pts, 12);
    }

    #[test]
    fn batch_c_master_ptolemaic_water_no_triple_mars_and_moon_excluded_and_valens_bound() {
        // Place all 5 hylegical places in Water signs using PtolemaicLilly triplicity + Egyptian bounds:
        // Wait: Place Sun, Moon, ASC, Fortune, SAN in Cancer/Scorpio/Pisces -> Mars rules Water triplicity (only +3 per Water place, NOT +9!).
        let planet_lons = [100.0, 100.0, 130.0, 160.0, 220.0, 190.0, 250.0];
        let rep = evaluate_master_raw(
            true,
            100.0, // 10° Cancer -> Fortune = 100 + 100 - 100 = 100° Cancer!
            &planet_lons,
            100.0,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                triplicity: TriplicityProfile::PtolemaicLilly,
                bounds: BoundsProfile::LillyPtolemaic,
                ..Default::default()
            },
        );
        // Five hylegical places in Cancer:
        // Domicile (Moon)=5*5=25, Exalt (Jupiter)=4*5=20, Triplicity (Mars ONCE, NOT 3x!)=3*5=15, Bound/Face: 10° Can in Lilly = Ve bound (+2*5=10), Ve face (+1*5=5).
        // Checksum per place = 5 + 4 + 3 + 2 + 1 = 15 * 5 = 75 (previously Mars triple-counted -> 105!).
        assert_eq!(rep.essential_checksum, 75);

        // ExcludeBothLights when Moon leads raw tally: headline must say "Moon excluded", never "Sun excluded"
        let rep_excl = evaluate_master_raw(
            true,
            100.0,
            &planet_lons,
            100.0,
            ClassicalPlanet::Moon,
            ClassicalPlanet::Moon,
            &MasterOfNativityConfig {
                luminary_policy: LuminaryMasterPolicy::ExcludeBothLights,
                triplicity: TriplicityProfile::PtolemaicLilly,
                bounds: BoundsProfile::LillyPtolemaic,
                ..Default::default()
            },
        );
        assert_eq!(rep_excl.almuten_raw_leader, ClassicalPlanet::Moon);
        assert!(
            rep_excl.master_basis.contains("Moon excluded"),
            "Unexpected exclusion basis: {}",
            rep_excl.master_basis
        );

        // ValensBound uses Egyptian bounds even if cfg.bounds == LillyPtolemaic, consistently in winner & oikodespotes_bound
        let val = evaluate_master_raw(
            true,
            100.0,
            &planet_lons,
            100.0,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                hellenistic_method: HellenisticMasterMethod::ValensBound,
                bounds: BoundsProfile::LillyPtolemaic,
                ..Default::default()
            },
        );
        assert_eq!(val.oikodespotes_bound, bounds_ruler(val.predominator_lon, BoundsProfile::Egyptian));
    }

    #[test]
    fn modern_outers_disabled_by_default_keeps_classical_7() {
        let planet_lons = [345.0, 345.0, 10.0, 40.0, 70.0, 130.0, 190.0];
        let speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
        let outers = [310.0, 340.0, 220.0];
        let syz = PrenatalSyzygyInfo {
            kind: "Syzygy".into(),
            active_lon: 342.0,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Pisces".into(),
            rule_note: "Test".into(),
        };
        let rep = evaluate_master_raw_with_outers(
            true,
            345.0,
            255.0,
            &planet_lons,
            &speeds,
            None,
            Some(&outers),
            None,
            None,
            syz,
            ClassicalPlanet::Mars,
            ClassicalPlanet::Venus,
            &MasterOfNativityConfig::default(),
        );
        assert!(!rep.allow_modern_planets);
        assert_eq!(rep.almuten_rows.len(), 7);
        assert_eq!(rep.kurios_candidates.len(), 7);
        assert!(!rep.master_planet.is_modern_outer());
    }

    #[test]
    fn modern_outers_opt_in_allows_neptune_or_pluto_almuten_win() {
        // Day chart, all 5 Hylegical Places at 22 deg Scorpio (232 deg), IbnEzraSectTriplicity:
        // Day Water triplicity is Venus; 22 deg Sco bound is Saturn; 22 deg Sco face is Venus.
        // Mars (cadent/averse 12th Libra 202 deg): 25 domicile + 2 house = 27.
        // Pluto (1st Scorpio 232 deg): 25 co-domicile + 12 house = 37 -> Pluto wins cleanly!
        let planet_lons = [232.0, 232.0, 260.0, 290.0, 202.0, 320.0, 50.0];
        let speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
        let outers = [100.0, 140.0, 232.0];
        let syz = PrenatalSyzygyInfo {
            kind: "Syzygy".into(),
            active_lon: 232.0,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Scorpio".into(),
            rule_note: "Test".into(),
        };
        let rep = evaluate_master_raw_with_outers(
            true,
            232.0,
            142.0,
            &planet_lons,
            &speeds,
            None,
            Some(&outers),
            None,
            None,
            syz,
            ClassicalPlanet::Jupiter,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                lens: MasterLens::Medieval,
                almuten_variant: AlmutenVariant::IbnEzraSectTriplicity,
                allow_modern_planets: true,
                ..Default::default()
            },
        );
        assert!(rep.allow_modern_planets);
        assert_eq!(rep.almuten_rows.len(), 10);
        assert_eq!(rep.almuten_winner, MasterPlanet::Pluto);
        assert_eq!(rep.master_planet, MasterPlanet::Pluto);
        let pluto_row = rep
            .almuten_rows
            .iter()
            .find(|r| r.planet == MasterPlanet::Pluto)
            .unwrap();
        assert_eq!(pluto_row.essential_pts, 25);
        assert_eq!(pluto_row.day_pts, 0);
        assert_eq!(pluto_row.hour_pts, 0);
        assert!(!rep.kurios_candidates.iter().find(|c| c.planet == MasterPlanet::Pluto).unwrap().in_sect);
    }

    #[test]
    fn modern_outer_with_zero_essential_pts_is_disqualified() {
        // Place all 5 Hylegical Places in Cancer (100 deg) — zero rulership for Uranus.
        // Put Uranus in 1st house Cancer (12 house pts, 0 essential pts).
        let planet_lons = [100.0, 100.0, 130.0, 160.0, 220.0, 190.0, 250.0];
        let speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
        let outers = [105.0, 220.0, 220.0];
        let syz = PrenatalSyzygyInfo {
            kind: "Syzygy".into(),
            active_lon: 100.0,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Cancer".into(),
            rule_note: "Test".into(),
        };
        let rep = evaluate_master_raw_with_outers(
            true,
            100.0,
            10.0,
            &planet_lons,
            &speeds,
            None,
            Some(&outers),
            None,
            None,
            syz,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Sun,
            &MasterOfNativityConfig {
                lens: MasterLens::Medieval,
                allow_modern_planets: true,
                ..Default::default()
            },
        );
        let ur_row = rep
            .almuten_rows
            .iter()
            .find(|r| r.planet == MasterPlanet::Uranus)
            .unwrap();
        assert_eq!(ur_row.essential_pts, 0);
        assert!(!ur_row.eligible_as_master);
        assert!(rep.disqualifications.iter().any(|d| d.planet == MasterPlanet::Uranus && d.role == "Almuten Master Crown"));
        assert_ne!(rep.almuten_winner, MasterPlanet::Uranus);
    }

    #[test]
    fn oikodespotes_gives_classical_priority_then_modern_co_ruler_fallback() {
        // Day chart: Predominator Sun in Scorpio (225 deg).
        // Case A: Mars in Cancer (witnessing Scorpio, not combust), Pluto in Virgo (witnessing) -> Classical Mars MUST win.
        let syz = PrenatalSyzygyInfo {
            kind: "Syzygy".into(),
            active_lon: 225.0,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Scorpio".into(),
            rule_note: "Test".into(),
        };
        let speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
        let lons_a = [225.0, 165.0, 240.0, 250.0, 105.0, 15.0, 315.0];
        let outers = [45.0, 105.0, 165.0]; // Pluto witnessing Scorpio in Virgo
        let rep_a = evaluate_master_raw_with_outers(
            true,
            220.0,
            130.0,
            &lons_a,
            &speeds,
            None,
            Some(&outers),
            None,
            None,
            syz.clone(),
            ClassicalPlanet::Mars,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                allow_modern_planets: true,
                ..Default::default()
            },
        );
        assert_eq!(rep_a.oikodespotes_winner, ClassicalPlanet::Mars);

        // Case B: Mars combust at 222 deg (3 deg from Sun 225) & Moon in Libra (195) -> next sign from Moon is Scorpio;
        // Pluto in Capricorn (285) witnesses both Scorpio (sextile) & Moon in Libra (square) cleanly -> Pluto wins Porphyry Oikodespotes & Firmicus IV.19.
        let lons_b = [225.0, 195.0, 240.0, 250.0, 222.0, 15.0, 315.0];
        let outers_b = [45.0, 105.0, 285.0];
        let rep_b = evaluate_master_raw_with_outers(
            true,
            220.0,
            130.0,
            &lons_b,
            &speeds,
            None,
            Some(&outers_b),
            None,
            None,
            syz.clone(),
            ClassicalPlanet::Mars,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                allow_modern_planets: true,
                ..Default::default()
            },
        );
        assert_eq!(rep_b.oikodespotes_winner, MasterPlanet::Pluto);
        assert!(rep_b.oikodespotes_basis.contains("Modern Co-Domicile"));

        let rep_firm = evaluate_master_raw_with_outers(
            true,
            220.0,
            130.0,
            &lons_b,
            &speeds,
            None,
            Some(&outers_b),
            None,
            None,
            syz,
            ClassicalPlanet::Mars,
            ClassicalPlanet::Jupiter,
            &MasterOfNativityConfig {
                lens: MasterLens::Hellenistic,
                hellenistic_method: HellenisticMasterMethod::FirmicusMaternus,
                allow_modern_planets: true,
                ..Default::default()
            },
        );
        assert_eq!(rep_firm.firmicus_dominus, MasterPlanet::Pluto);
        assert!(rep_firm.firmicus_trace.contains("Modern outer co-ruler"));
    }

    #[test]
    fn kurios_modern_outers_only_station_never_heliacal_phase() {
        // ASC 15 deg Aries (sign 0). Uranus in 3rd house Gemini (75 deg) with Sun at 60 deg (sep = 15 deg,
        // inside 12..20 classical heliacal window) at normal prograde speed -> MUST have NO heliacal role!
        let planet_lons = [60.0, 125.0, 30.0, 15.0, 180.0, 210.0, 240.0];
        let speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
        let outers = [75.0, 160.0, 270.0];
        let syz = PrenatalSyzygyInfo {
            kind: "Syzygy".into(),
            active_lon: 60.0,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Gemini".into(),
            rule_note: "Test".into(),
        };
        let cfg = MasterOfNativityConfig {
            lens: MasterLens::Hellenistic,
            allow_modern_planets: true,
            ..Default::default()
        };
        let rep_norm = evaluate_master_raw_with_outers(
            true,
            15.0,
            285.0,
            &planet_lons,
            &speeds,
            None,
            Some(&outers),
            Some(&[0.01173, 0.00598, 0.00397]),
            None,
            syz.clone(),
            ClassicalPlanet::Sun,
            ClassicalPlanet::Venus,
            &cfg,
        );
        let ur_norm = rep_norm
            .kurios_candidates
            .iter()
            .find(|c| c.planet == MasterPlanet::Uranus)
            .unwrap();
        assert!(ur_norm.roles.is_empty(), "Expected no false heliacal roles, got {:?}", ur_norm.roles);

        // Stationary Uranus (< 5% mean speed) -> MUST get "Station (Modern outer)"
        let rep_stat = evaluate_master_raw_with_outers(
            true,
            15.0,
            285.0,
            &planet_lons,
            &speeds,
            None,
            Some(&outers),
            Some(&[0.0001, 0.00598, 0.00397]),
            None,
            syz,
            ClassicalPlanet::Sun,
            ClassicalPlanet::Venus,
            &cfg,
        );
        let ur_stat = rep_stat
            .kurios_candidates
            .iter()
            .find(|c| c.planet == MasterPlanet::Uranus)
            .unwrap();
        assert!(ur_stat.roles.iter().any(|r| r == "Station (Modern outer)"));
    }

    #[test]
    fn sun_still_never_crowned_with_modern_outers_enabled() {
        let planet_lons = [135.0, 138.0, 140.0, 105.0, 165.0, 255.0, 195.0];
        let speeds = [0.9856, 13.1764, 1.1, 1.0, 0.52, 0.08, 0.03];
        let outers = [315.0, 345.0, 225.0];
        let syz = PrenatalSyzygyInfo {
            kind: "Syzygy".into(),
            active_lon: 132.0,
            active_luminary: ClassicalPlanet::Sun,
            sign_name: "Leo".into(),
            rule_note: "Test".into(),
        };
        for lens in [MasterLens::Medieval, MasterLens::Hellenistic, MasterLens::Modern] {
            let rep = evaluate_master_raw_with_outers(
                true,
                225.0,
                135.0,
                &planet_lons,
                &speeds,
                None,
                Some(&outers),
                None,
                None,
                syz.clone(),
                ClassicalPlanet::Sun,
                ClassicalPlanet::Sun,
                &MasterOfNativityConfig {
                    lens,
                    allow_modern_planets: true,
                    ..Default::default()
                },
            );
            assert_ne!(rep.master_planet, MasterPlanet::Sun);
            assert_ne!(rep.almuten_winner, MasterPlanet::Sun);
            assert_ne!(rep.oikodespotes_winner, MasterPlanet::Sun);
            assert_ne!(rep.kurios_winner, MasterPlanet::Sun);
            assert_ne!(rep.firmicus_dominus, MasterPlanet::Sun);
        }
    }

    #[test]
    fn master_config_serde_backward_compat_defaults_allow_modern_false() {
        let empty: MasterOfNativityConfig = serde_json::from_str("{}").unwrap();
        assert!(!empty.allow_modern_planets);
        let enabled: MasterOfNativityConfig =
            serde_json::from_str(r#"{"allowModernPlanets":true}"#).unwrap();
        assert!(enabled.allow_modern_planets);
    }
}
