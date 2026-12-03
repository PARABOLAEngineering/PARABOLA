//! Seven Hermetic Lots (Golden Circle)
//! Pure compiled-in math: personal_point + significator - trigger.

use crate::chart_model::Chart;
use crate::zr::Planet;

#[derive(Copy, Clone, Debug, Eq, PartialEq, Hash)]
pub enum LotId {
    FortuneCore,
    SpiritCore,
}

#[derive(Copy, Clone, Debug)]
pub enum FormulaPoint {
    Asc,
    Planet(Planet),
    Lot(LotId),
}

#[derive(Copy, Clone, Debug)]
pub struct LotFormula {
    pub personal_point: FormulaPoint,
    pub significator: FormulaPoint,
    pub trigger: FormulaPoint,
}

#[derive(Copy, Clone, Debug)]
pub enum PolarityVariant {
    Single(LotFormula),
    DayNight { day: LotFormula, night: LotFormula },
}

#[derive(Copy, Clone, Debug, Eq, PartialEq, Hash)]
pub enum HermeticLot {
    Fortune,
    Spirit,
    Eros,
    Victory,
    Necessity,
    Courage,
    Nemesis,
}

/// All seven Hermetic lots with correct day/night handling.
pub static HERMETIC_LOTS: &[(HermeticLot, &'static str, PolarityVariant)] = &[
    // 1. Fortune
    (
        HermeticLot::Fortune,
        "Fortune",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Moon),
                trigger: FormulaPoint::Planet(Planet::Sun),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Sun),
                trigger: FormulaPoint::Planet(Planet::Moon),
            },
        },
    ),
    // 2. Spirit
    (
        HermeticLot::Spirit,
        "Spirit",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Sun),
                trigger: FormulaPoint::Planet(Planet::Moon),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Moon),
                trigger: FormulaPoint::Planet(Planet::Sun),
            },
        },
    ),
    // 3. Eros (Paulus/Firmicus): Day = Asc + Venus - Spirit; Night = Asc + Spirit - Venus
    (
        HermeticLot::Eros,
        "Eros",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Venus),
                trigger: FormulaPoint::Lot(LotId::SpiritCore),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Lot(LotId::SpiritCore),
                trigger: FormulaPoint::Planet(Planet::Venus),
            },
        },
    ),
    // 4. Victory / Nike (Paulus/Firmicus): Day = Asc + Jupiter - Spirit; Night = Asc + Spirit - Jupiter
    (
        HermeticLot::Victory,
        "Victory",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Jupiter),
                trigger: FormulaPoint::Lot(LotId::SpiritCore),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Lot(LotId::SpiritCore),
                trigger: FormulaPoint::Planet(Planet::Jupiter),
            },
        },
    ),
    // 5. Necessity / Anankē (Paulus Ch. 23): Day = Asc + Fortune - Mercury; Night = Asc + Mercury - Fortune
    (
        HermeticLot::Necessity,
        "Necessity",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Lot(LotId::FortuneCore),
                trigger: FormulaPoint::Planet(Planet::Mercury),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Mercury),
                trigger: FormulaPoint::Lot(LotId::FortuneCore),
            },
        },
    ),
    // 6. Courage / Tharsos (Paulus Ch. 23): Day = Asc + Fortune - Mars; Night = Asc + Mars - Fortune
    (
        HermeticLot::Courage,
        "Courage",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Lot(LotId::FortuneCore),
                trigger: FormulaPoint::Planet(Planet::Mars),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Mars),
                trigger: FormulaPoint::Lot(LotId::FortuneCore),
            },
        },
    ),
    // 7. Nemesis (Paulus Ch. 23): Day = Asc + Fortune - Saturn; Night = Asc + Saturn - Fortune
    (
        HermeticLot::Nemesis,
        "Nemesis",
        PolarityVariant::DayNight {
            day: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Lot(LotId::FortuneCore),
                trigger: FormulaPoint::Planet(Planet::Saturn),
            },
            night: LotFormula {
                personal_point: FormulaPoint::Asc,
                significator: FormulaPoint::Planet(Planet::Saturn),
                trigger: FormulaPoint::Lot(LotId::FortuneCore),
            },
        },
    ),
];

/// Compute one Hermetic lot for a chart.
pub fn compute_hermetic_lot(chart: &Chart, lot: HermeticLot, is_day: bool) -> Option<f64> {
    let (_, _, variant) = HERMETIC_LOTS.iter().find(|(id, _, _)| *id == lot)?;

    // 1. Resolve formula variant
    let formula = match variant {
        PolarityVariant::Single(f) => *f,

        PolarityVariant::DayNight { day, night } => {
            if is_day {
                *day
            } else {
                *night
            }
        }
    };

    // 2. Evaluate personal point, significator, trigger → longitude values
    let p = resolve_formula_point(chart, formula.personal_point, is_day)?;
    let s = resolve_formula_point(chart, formula.significator, is_day)?;
    let t = resolve_formula_point(chart, formula.trigger, is_day)?;

    Some(normalize_deg(p + s - t))
}

/// Compute all 7 Hermetic lots at once.
pub fn compute_all_hermetic(chart: &Chart, is_day: bool) -> Vec<(HermeticLot, f64)> {
    HERMETIC_LOTS
        .iter()
        .filter_map(|(id, _, _)| compute_hermetic_lot(chart, *id, is_day).map(|lon| (*id, lon)))
        .collect()
}

/// Resolve a formula point to a longitude.
pub fn resolve_formula_point(chart: &Chart, point: FormulaPoint, is_day: bool) -> Option<f64> {
    match point {
        FormulaPoint::Asc => {
            // Asc is index 0 in the legacy ascmc array (usually).
            // But in our Chart struct: `ascmc: Option<[f64; 10]>`.
            // Index 0 = Asc, 1 = MC, 2 = ARMC, 3 = Vertex...
            chart.ascmc.as_ref().map(|a| a[0])
        }
        FormulaPoint::Planet(p) => {
            // Map crate::zr::Planet enum to name string or ID?
            // Our Chart has `planets: Vec<PlanetPosition>`.
            // We need to map enum -> name.
            let name = match p {
                Planet::Sun => "Sun",
                Planet::Moon => "Moon",
                Planet::Mercury => "Mercury",
                Planet::Venus => "Venus",
                Planet::Mars => "Mars",
                Planet::Jupiter => "Jupiter",
                Planet::Saturn => "Saturn",
            };
            chart
                .planets
                .iter()
                .find(|pp| pp.name == name)
                .map(|pp| pp.lon)
        }
        FormulaPoint::Lot(id) => match id {
            LotId::FortuneCore => compute_hermetic_lot(chart, HermeticLot::Fortune, is_day),
            LotId::SpiritCore => compute_hermetic_lot(chart, HermeticLot::Spirit, is_day),
        },
    }
}

pub fn normalize_deg(d: f64) -> f64 {
    laminar_one::geom::mod_360(d)
}

// ─────────────────────────────────────────────────────────────────────────────
// Jyotish Special Lagnas (Visesha Lagna), Aprakasha Grahas, Gulika/Mandi & Kaal Velas
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VarnadaConvention {
    #[default]
    ContinuousAngleJHora,
    SignOnlyBphs,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum GulikaMandiProfile {
    #[default]
    DistinctBphsVsPhaladeepika,
    BphsStartAndMiddle,
    IdenticalPhaladeepika,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpecialLagnamPoint {
    pub id: String,
    pub name: String,
    pub lon_deg: Option<f64>,
    pub sign_index: Option<u8>,
    pub sign_name: Option<String>,
    pub deg_in_sign: Option<f64>,
    pub rule_summary: String,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpecialLagnaSuite {
    pub hours_from_sunrise: Option<f64>,
    pub polar_regime: bool,
    pub points: Vec<SpecialLagnamPoint>,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AprakashaSuite {
    pub dhuma: f64,
    pub vyatipata: f64,
    pub parivesha: f64,
    pub indrachapa: f64,
    pub upaketu: f64,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KaalVelaTimeSpec {
    pub id: String,
    pub name: String,
    pub jd_ut: f64,
    pub offset_hours_from_span_start: f64,
    pub lon_deg: Option<f64>,
    pub sign_index: Option<u8>,
    pub sign_name: Option<String>,
    pub rule_summary: String,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UpagrahaSuite {
    pub is_day_birth: Option<bool>,
    pub span_start_jd: Option<f64>,
    pub span_end_jd: Option<f64>,
    pub weekday_sun0: u8,
    pub polar_regime: bool,
    pub status_note: Option<String>,
    pub aprakasha: AprakashaSuite,
    pub kaal_velas: Vec<KaalVelaTimeSpec>,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JyotishSpecialPointsReport {
    pub jd_ut: f64,
    pub special_lagnas: SpecialLagnaSuite,
    pub upagrahas: UpagrahaSuite,
}

fn sign_lord_0based_classical(sign_idx: usize) -> usize {
    // 0=Sun, 1=Moon, 2=Mars, 3=Mercury, 4=Jupiter, 5=Venus, 6=Saturn
    match sign_idx % 12 {
        0 | 7 => 2,  // Mars
        1 | 6 => 5,  // Venus
        2 | 5 => 3,  // Mercury
        3 => 1,      // Moon
        4 => 0,      // Sun
        8 | 11 => 4, // Jupiter
        _ => 6,      // Saturn (Capricorn 9, Aquarius 10)
    }
}

fn make_lagna_pt(id: &str, name: &str, lon_opt: Option<f64>, rule: &str) -> SpecialLagnamPoint {
    let clean = lon_opt.map(normalize_deg);
    let s = clean.map(|l| (l / 30.0).floor() as usize % 12);
    SpecialLagnamPoint {
        id: id.to_string(),
        name: name.to_string(),
        lon_deg: clean,
        sign_index: s.map(|i| i as u8),
        sign_name: s.map(|i| crate::zodiac::sign_name(i).to_string()),
        deg_in_sign: clean.map(|l| l % 30.0),
        rule_summary: rule.to_string(),
    }
}

pub fn compute_aprakasha(sun_lon_sid: f64) -> AprakashaSuite {
    let s = normalize_deg(sun_lon_sid);
    let dhuma = normalize_deg(s + 133.0 + (20.0 / 60.0));
    let vyatipata = normalize_deg(360.0 - dhuma);
    let parivesha = normalize_deg(vyatipata + 180.0);
    let indrachapa = normalize_deg(dhuma + 180.0);
    let upaketu = normalize_deg(s - 30.0);
    AprakashaSuite {
        dhuma,
        vyatipata,
        parivesha,
        indrachapa,
        upaketu,
    }
}

/// Computes all 7 Special Lagnas (BL, HL, GL from `λ_sr`; SL from Asc + Moon; PP from birth Sun;
/// Indu from 9L Kala sum; Varnada in Continuous/SignOnly mode).
pub fn compute_special_lagnas_raw(
    sun_sunrise_lon_sid: Option<f64>,
    sun_birth_lon_sid: f64,
    moon_birth_lon_sid: f64,
    asc_lon_sid: f64,
    hours_from_sunrise: Option<f64>,
    varnada_conv: VarnadaConvention,
) -> SpecialLagnaSuite {
    use laminar_one::geom::{CircleTicks, TICKS_PER_NAKSHATRA};

    let asc = normalize_deg(asc_lon_sid);
    let sun_b = normalize_deg(sun_birth_lon_sid);
    let moon_b = normalize_deg(moon_birth_lon_sid);

    let (bl, hl, gl, pp) = match (sun_sunrise_lon_sid, hours_from_sunrise) {
        (Some(sr), Some(dt_h)) => {
            let sun_sr = normalize_deg(sr);
            let bl_v = Some(normalize_deg(sun_sr + 15.0 * dt_h));
            let hl_v = Some(normalize_deg(sun_sr + 30.0 * dt_h));
            let gl_v = Some(normalize_deg(sun_sr + 75.0 * dt_h));
            let sun_sign = ((sun_b / 30.0).floor() as usize) % 12;
            let shift = match sun_sign % 3 {
                0 => 0.0,
                1 => 240.0,
                _ => 120.0,
            };
            let pp_v = Some(normalize_deg(sun_b + shift + 300.0 * dt_h));
            (bl_v, hl_v, gl_v, pp_v)
        }
        _ => (None, None, None, None),
    };

    // Sree Lagna = Asc + 360 * f_moon_nak
    let moon_ticks = CircleTicks::from_deg(moon_b);
    let nak_rem = moon_ticks.0 % TICKS_PER_NAKSHATRA;
    let f_moon_nak = (nak_rem as f64) / (TICKS_PER_NAKSHATRA as f64);
    let sl_v = Some(normalize_deg(asc + 360.0 * f_moon_nak));

    // Indu Lagna (Uttara Kalamrita): 9th lord from Lagna + 9th lord from Moon Kalas
    const KALAS: [u32; 7] = [30, 16, 6, 8, 10, 12, 1];
    let asc_sign = ((asc / 30.0).floor() as usize) % 12;
    let moon_sign = ((moon_b / 30.0).floor() as usize) % 12;
    let l9_asc = sign_lord_0based_classical((asc_sign + 8) % 12);
    let l9_moon = sign_lord_0based_classical((moon_sign + 8) % 12);
    let sum_mod = ((KALAS[l9_asc] + KALAS[l9_moon]) % 12) as usize;
    let steps = if sum_mod == 0 { 12 } else { sum_mod };
    let indu_sign = (moon_sign + steps - 1) % 12;
    let indu_v = Some((indu_sign as f64) * 30.0 + (asc % 30.0));

    // Varnada Lagna (requires Hora Lagna)
    let vl_v = hl.map(|hl_deg| match varnada_conv {
        VarnadaConvention::SignOnlyBphs => {
            let hs = ((hl_deg / 30.0).floor() as usize) % 12;
            let lagna_odd = asc_sign.is_multiple_of(2);
            let hl_odd = hs.is_multiple_of(2);
            let c1 = if lagna_odd { asc_sign + 1 } else { 12 - asc_sign };
            let c2 = if hl_odd { hs + 1 } else { 12 - hs };
            let mut val = if lagna_odd == hl_odd {
                c1 + c2
            } else {
                c1.abs_diff(c2)
            };
            val = ((val + 11) % 12) + 1;
            let vsign = if lagna_odd { val - 1 } else { (12 - val) % 12 };
            (vsign as f64) * 30.0 + (asc % 30.0)
        }
        VarnadaConvention::ContinuousAngleJHora => {
            let hs = ((hl_deg / 30.0).floor() as usize) % 12;
            let lagna_odd = asc_sign.is_multiple_of(2);
            let hl_odd = hs.is_multiple_of(2);
            let d1 = if lagna_odd { asc } else { 360.0 - asc };
            let d2 = if hl_odd { hl_deg } else { 360.0 - hl_deg };
            let comb = if lagna_odd == hl_odd {
                normalize_deg(d1 + d2)
            } else {
                normalize_deg((d1 - d2).abs())
            };
            if lagna_odd { comb } else { normalize_deg(360.0 - comb) }
        }
    });

    SpecialLagnaSuite {
        hours_from_sunrise,
        polar_regime: sun_sunrise_lon_sid.is_none() || hours_from_sunrise.is_none(),
        points: vec![
            make_lagna_pt("bhava", "Bhava Lagna", bl, "λ_sr + 15°·Δt_h (1 sign / 2 hr)"),
            make_lagna_pt("hora", "Hora Lagna", hl, "λ_sr + 30°·Δt_h (1 sign / 1 hr)"),
            make_lagna_pt("ghati", "Ghati Lagna", gl, "λ_sr + 75°·Δt_h (1 sign / 24 min)"),
            make_lagna_pt("sree", "Sree Lagna", sl_v, "λ_Asc + 360°·f_Moon_Nak"),
            make_lagna_pt("pranapada", "Pranapada Lagna", pp, "λ_Sun_birth + ModalityShift + 300°·Δt_h"),
            make_lagna_pt("varnada", "Varnada Lagna", vl_v, "Lagna & Hora Lagna odd/even combination"),
            make_lagna_pt("indu", "Indu Lagna", indu_v, "9L(Asc) + 9L(Moon) Kala mod 12 from Moon"),
        ],
    }
}

/// Computes exact JD offsets (without casting houses) for Gulika, Mandi & 4 Kaal Velas inside `[span_start_jd, span_end_jd]`.
pub fn compute_kaal_vela_times_raw(
    is_day: bool,
    span_start_jd: f64,
    span_end_jd: f64,
    weekday_sun0: u8,
    profile: GulikaMandiProfile,
) -> Vec<(String, String, f64, String)> {
    let span = (span_end_jd - span_start_jd).max(0.0);
    let wd = (weekday_sun0 % 7) as i32;
    let octant = span / 8.0;

    let part_start = |ruler_sun0: i32| -> f64 {
        let k = if is_day {
            (ruler_sun0 + 7 - wd).rem_euclid(7)
        } else {
            (ruler_sun0 + 10 - wd).rem_euclid(7)
        };
        span_start_jd + (k as f64) * octant
    };

    const PD_DAY: [f64; 7] = [26.0, 22.0, 18.0, 14.0, 10.0, 6.0, 2.0];
    const PD_NIGHT: [f64; 7] = [10.0, 6.0, 2.0, 26.0, 22.0, 18.0, 14.0];

    let gulika_start = part_start(6);
    let gulika_mid = gulika_start + 0.5 * octant;
    let pd_ghati = if is_day { PD_DAY[wd as usize] } else { PD_NIGHT[wd as usize] };
    let pd_mandi = span_start_jd + (pd_ghati / 30.0) * span;

    let (gulika_jd, gulika_rule, mandi_jd, mandi_rule) = match profile {
        GulikaMandiProfile::DistinctBphsVsPhaladeepika => (
            gulika_start,
            "BPHS 8-part Saturn octant start",
            pd_mandi,
            "Phaladeepika Ch.25 30-ghati scaled",
        ),
        GulikaMandiProfile::BphsStartAndMiddle => (
            gulika_start,
            "BPHS 8-part Saturn octant start",
            gulika_mid,
            "BPHS 8-part Saturn octant mid-point",
        ),
        GulikaMandiProfile::IdenticalPhaladeepika => (
            pd_mandi,
            "Phaladeepika Ch.25 30-ghati scaled",
            pd_mandi,
            "Phaladeepika Ch.25 30-ghati scaled",
        ),
    };

    vec![
        ("gulika".into(), "Gulika".into(), gulika_jd, gulika_rule.into()),
        ("mandi".into(), "Mandi".into(), mandi_jd, mandi_rule.into()),
        ("kaala".into(), "Kaala".into(), part_start(0), "Sun 8-part octant start".into()),
        ("mrityu".into(), "Mrityu".into(), part_start(2), "Mars 8-part octant start".into()),
        ("ardhaprahara".into(), "Ardhaprahara".into(), part_start(3), "Mercury 8-part octant start".into()),
        ("yamaghantaka".into(), "Yamaghantaka".into(), part_start(4), "Jupiter 8-part octant start".into()),
    ]
}

fn sidereal_sun_and_asc_at_jd(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    ayanamsa_id: i32,
) -> (Option<f64>, Option<f64>) {
    use laminar_one::bindings::{
        SE_SUN, SEFLG_SIDEREAL, SEFLG_SWIEPH, swe_calc_ut, swe_get_ayanamsa_ex_ut, swe_houses_ex2,
        swe_set_sid_mode,
    };
    let _guard = laminar_one::sidereal::ScopedStateGuard::reset_on_drop();
    unsafe {
        swe_set_sid_mode(ayanamsa_id, 0.0, 0.0);
    }
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as std::os::raw::c_char; 256];
    let sun_lon = unsafe {
        if swe_calc_ut(jd_ut, SE_SUN as i32, (SEFLG_SWIEPH | SEFLG_SIDEREAL) as i32, xx.as_mut_ptr(), serr.as_mut_ptr()) >= 0 {
            Some(normalize_deg(xx[0]))
        } else {
            None
        }
    };
    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let mut cusp_speed = [0.0f64; 13];
    let mut ascmc_speed = [0.0f64; 10];
    let mut aya = 0.0f64;
    let asc = unsafe {
        let _ = swe_get_ayanamsa_ex_ut(jd_ut, SEFLG_SWIEPH as i32, &mut aya, serr.as_mut_ptr());
        let rc = swe_houses_ex2(
            jd_ut,
            SEFLG_SWIEPH as i32,
            lat,
            lon,
            b'W' as i32,
            cusps.as_mut_ptr(),
            ascmc.as_mut_ptr(),
            cusp_speed.as_mut_ptr(),
            ascmc_speed.as_mut_ptr(),
            serr.as_mut_ptr(),
        );
        if rc >= 0 { Some(normalize_deg(ascmc[0] - aya)) } else { None }
    };
    (sun_lon, asc)
}

/// Computes Special Lagnas, Aprakasha Grahas, and Gulika/Mandi/Kaal Velas for a real chart instant.
/// Never fabricates 06:00/18:00 sunrise/sunset on circumpolar latitudes (`T10` safety).
#[allow(clippy::too_many_arguments)]
pub fn compute_jyotish_special_points(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    ayanamsa_id: i32,
    sun_birth_lon_sid: f64,
    moon_birth_lon_sid: f64,
    asc_birth_lon_sid: f64,
    varnada_conv: VarnadaConvention,
    profile: GulikaMandiProfile,
) -> JyotishSpecialPointsReport {
    use chrono::Datelike;
    use laminar_one::bindings::SE_SUN;
    use laminar_one::geom::{RiseSetConvention, RiseTransOutcome, compute_rise_set_ut};

    let conv = RiseSetConvention::DiscCenterGeometric;
    let aprakasha = compute_aprakasha(sun_birth_lon_sid);

    let prev_sr = compute_rise_set_ut(jd_ut - 1.05, SE_SUN as i32, lat, lon, 0.0, true, conv);
    let next_sr = match prev_sr {
        RiseTransOutcome::Event { jd_ut: sr } => {
            if sr > jd_ut {
                compute_rise_set_ut(jd_ut - 1.5, SE_SUN as i32, lat, lon, 0.0, true, conv)
            } else {
                RiseTransOutcome::Event { jd_ut: sr }
            }
        }
        other => other,
    };

    let dt_utc = crate::chart_model::jd_to_utc(jd_ut);
    let fallback_wd = dt_utc.weekday().num_days_from_sunday() as u8;

    let (sr_jd_opt, ss_jd_opt, nsr_jd_opt, polar_note) = match next_sr {
        RiseTransOutcome::Event { jd_ut: sr } => {
            let ss_res = compute_rise_set_ut(sr, SE_SUN as i32, lat, lon, 0.0, false, conv);
            let nsr_res = compute_rise_set_ut(sr + 0.2, SE_SUN as i32, lat, lon, 0.0, true, conv);
            match (ss_res, nsr_res) {
                (RiseTransOutcome::Event { jd_ut: ss }, RiseTransOutcome::Event { jd_ut: nsr }) => {
                    (Some(sr), Some(ss), Some(nsr), None)
                }
                _ => (None, None, None, Some("Circumpolar day/night — sunrise/sunset span undefined".to_string())),
            }
        }
        RiseTransOutcome::CircumpolarAlwaysAbove { .. } | RiseTransOutcome::CircumpolarAlwaysBelow { .. } => {
            (None, None, None, Some("Circumpolar regime — sunrise-dependent points deferred".to_string()))
        }
        RiseTransOutcome::Unavailable { reason } => (None, None, None, Some(reason)),
    };

    let (special_lagnas, upagrahas) = if let (Some(sr), Some(ss), Some(nsr)) = (sr_jd_opt, ss_jd_opt, nsr_jd_opt) {
        let is_day = jd_ut >= sr && jd_ut < ss;
        let (span_s, span_e) = if is_day { (sr, ss) } else { (ss, nsr) };
        let hours_from_sr = (jd_ut - sr) * 24.0;
        let (sr_sun_lon, _) = sidereal_sun_and_asc_at_jd(sr, lat, lon, ayanamsa_id);
        // Vedic Vara runs sunrise-to-sunrise; approximate local solar day via lon/15h shift on sr
        let sr_local_dt = crate::chart_model::jd_to_utc(sr + lon / 360.0);
        let vara_wd = sr_local_dt.weekday().num_days_from_sunday() as u8;

        let special_lagnas = compute_special_lagnas_raw(
            sr_sun_lon,
            sun_birth_lon_sid,
            moon_birth_lon_sid,
            asc_birth_lon_sid,
            Some(hours_from_sr),
            varnada_conv,
        );
        let times = compute_kaal_vela_times_raw(is_day, span_s, span_e, vara_wd, profile);
        let kaal_velas = times
            .into_iter()
            .map(|(id, name, t_jd, rule)| {
                let (_, asc_opt) = sidereal_sun_and_asc_at_jd(t_jd, lat, lon, ayanamsa_id);
                let s = asc_opt.map(|l| (l / 30.0).floor() as usize % 12);
                KaalVelaTimeSpec {
                    id,
                    name,
                    jd_ut: t_jd,
                    offset_hours_from_span_start: (t_jd - span_s) * 24.0,
                    lon_deg: asc_opt,
                    sign_index: s.map(|i| i as u8),
                    sign_name: s.map(|i| crate::zodiac::sign_name(i).to_string()),
                    rule_summary: rule,
                }
            })
            .collect();
        (
            special_lagnas,
            UpagrahaSuite {
                is_day_birth: Some(is_day),
                span_start_jd: Some(span_s),
                span_end_jd: Some(span_e),
                weekday_sun0: vara_wd,
                polar_regime: false,
                status_note: None,
                aprakasha,
                kaal_velas,
            },
        )
    } else {
        (
            compute_special_lagnas_raw(None, sun_birth_lon_sid, moon_birth_lon_sid, asc_birth_lon_sid, None, varnada_conv),
            UpagrahaSuite {
                is_day_birth: None,
                span_start_jd: None,
                span_end_jd: None,
                weekday_sun0: fallback_wd,
                polar_regime: true,
                status_note: polar_note,
                aprakasha,
                kaal_velas: Vec::new(),
            },
        )
    };

    JyotishSpecialPointsReport {
        jd_ut,
        special_lagnas,
        upagrahas,
    }
}

#[cfg(test)]
mod jyotish_lots_tests {
    use super::*;

    #[test]
    fn tv1_special_lagnas_aprakasha_and_gulika_mandi_match_golden() {
        let sr_sun = 224.25;
        let sun = 224.4375;
        let moon = 314.4375;
        let asc = 112.5;
        let lagnas = compute_special_lagnas_raw(
            Some(sr_sun),
            sun,
            moon,
            asc,
            Some(4.5),
            VarnadaConvention::ContinuousAngleJHora,
        );
        let get = |id: &str| lagnas.points.iter().find(|p| p.id == id).unwrap();
        assert!((get("bhava").lon_deg.unwrap() - 291.75).abs() < 1e-6);
        assert!((get("hora").lon_deg.unwrap() - 359.25).abs() < 1e-6);
        assert!((get("ghati").lon_deg.unwrap() - 201.75).abs() < 1e-6);
        assert!((get("sree").lon_deg.unwrap() - 322.3125).abs() < 1e-6);
        assert!((get("pranapada").lon_deg.unwrap() - 14.4375).abs() < 1e-6);
        assert_eq!(get("indu").sign_index, Some(7)); // Scorpio

        let ap = compute_aprakasha(sun);
        assert!((ap.dhuma - 357.7708333).abs() < 1e-4);
        assert!((ap.vyatipata - 2.2291667).abs() < 1e-4);
        assert!((ap.parivesha - 182.2291667).abs() < 1e-4);
        assert!((ap.indrachapa - 177.7708333).abs() < 1e-4);
        assert!((ap.upaketu - 194.4375).abs() < 1e-4);

        // Thu day sr=06:00 -> 0.25d, ss=18:00 -> 0.75d
        let kv_distinct = compute_kaal_vela_times_raw(true, 2451545.25, 2451545.75, 4, GulikaMandiProfile::DistinctBphsVsPhaladeepika);
        let gul_h = (kv_distinct[0].2 - 2451545.25) * 24.0;
        let man_h = (kv_distinct[1].2 - 2451545.25) * 24.0;
        assert!((gul_h - 3.0).abs() < 1e-7); // 09:00 = 06:00 + 3h
        assert!((man_h - 4.0).abs() < 1e-7); // 10:00 = 06:00 + 4h
        let kv_bphs = compute_kaal_vela_times_raw(true, 2451545.25, 2451545.75, 4, GulikaMandiProfile::BphsStartAndMiddle);
        let mid_h = (kv_bphs[1].2 - 2451545.25) * 24.0;
        assert!((mid_h - 3.75).abs() < 1e-7); // 09:45 = 06:00 + 3.75h
    }

    #[test]
    fn tv2_saturday_night_gulika_mandi_and_t10_polar_guard() {
        // Sat (wd=6) night 11h: ss=18:30 -> nsr=05:30
        let ss = 2451545.0;
        let nsr = ss + 11.0 / 24.0;
        let kv = compute_kaal_vela_times_raw(false, ss, nsr, 6, GulikaMandiProfile::DistinctBphsVsPhaladeepika);
        let gul_h_after_ss = (kv[0].2 - ss) * 24.0;
        let man_h_after_ss = (kv[1].2 - ss) * 24.0;
        // 18:30 + 4.125h = 22:37:30; 18:30 + 5h08m (14/30 * 11h = 5.133333h) = 23:38:00
        assert!((gul_h_after_ss - 4.125).abs() < 1e-7);
        assert!((man_h_after_ss - (14.0 * 11.0 / 30.0)).abs() < 1e-7);

        // T10: Tromso winter solstice never fabricates 06:00/18:00 sunrise
        let dec21 = 2460665.9;
        let polar = compute_jyotish_special_points(
            dec21,
            69.6492,
            18.9553,
            1,
            245.0,
            120.0,
            100.0,
            VarnadaConvention::ContinuousAngleJHora,
            GulikaMandiProfile::DistinctBphsVsPhaladeepika,
        );
        assert!(polar.upagrahas.polar_regime);
        assert!(polar.upagrahas.kaal_velas.is_empty());
        assert!(polar.special_lagnas.points.iter().find(|p| p.id == "bhava").unwrap().lon_deg.is_none());
        assert!(polar.special_lagnas.points.iter().find(|p| p.id == "indu").unwrap().lon_deg.is_some());
    }

    #[test]
    fn batch_c_hermetic_lots_all_seven_reverse_by_sect_with_paulus_base_lots() {
        use crate::chart_model::{ChartOptions, PlanetPosition};
        let mut chart = Chart {
            jd_ut: 2451545.0,
            planets: vec![
                PlanetPosition { name: "Sun", ipl: 0, lon: 280.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
                PlanetPosition { name: "Moon", ipl: 1, lon: 100.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
                PlanetPosition { name: "Mercury", ipl: 2, lon: 270.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
                PlanetPosition { name: "Venus", ipl: 3, lon: 240.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
                PlanetPosition { name: "Mars", ipl: 4, lon: 310.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
                PlanetPosition { name: "Jupiter", ipl: 5, lon: 25.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
                PlanetPosition { name: "Saturn", ipl: 6, lon: 40.0, lat: 0.0, distance: 1.0, ra: 0.0, dec: 0.0 },
            ],
            houses: None,
            ascmc: Some([15.0; 10]),
            options: ChartOptions::default(),
        };
        // ASC = 15; Moon=130, Sun=280 -> Day Fortune = 15 + 130 - 280 = 225, Day Spirit = 15 + 280 - 130 = 165
        chart.planets[1].lon = 130.0;
        // Necessity Day = Asc + Fortune - Mercury = 15 + 225 - 270 = 330
        // Necessity Night: Night Fortune = 15 + 280 - 130 = 165; Night Necessity = 15 + 270 - 165 = 120
        assert!((compute_hermetic_lot(&chart, HermeticLot::Necessity, true).unwrap() - 330.0).abs() < 1e-6);
        assert!((compute_hermetic_lot(&chart, HermeticLot::Necessity, false).unwrap() - 120.0).abs() < 1e-6);
        // Eros Day = 15 + 240 - 165 = 90; Night Spirit = 225, Eros Night = 15 + 225 - 240 = 0
        assert!((compute_hermetic_lot(&chart, HermeticLot::Eros, true).unwrap() - 90.0).abs() < 1e-6);
        assert!((compute_hermetic_lot(&chart, HermeticLot::Eros, false).unwrap() - 0.0).abs() < 1e-6);
    }
}
