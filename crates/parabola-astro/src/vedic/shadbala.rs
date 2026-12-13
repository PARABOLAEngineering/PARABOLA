//! Parashari Six-Fold Shadbala, Bhava Bala, Vimsopaka Bala, Ishta/Kashta Phala, and 4 Avasthas.

use std::os::raw::c_char;

use laminar_one::bindings::{SE_MEAN_NODE, SE_SUN, SE_TRUE_NODE, SEFLG_SWIEPH, swe_houses_ex2, swe_set_sid_mode};
use laminar_one::geom::{
    RiseSetConvention, RiseTransOutcome, compute_rise_set_ut, mod_360, shortest_separation_deg,
    signed_angle_diff_deg,
};
use serde::{Deserialize, Serialize};

use crate::chart_calc::FullChartAnalysis;
use crate::vedic::Graha;
use crate::vedic::varga::{VargaConventions, VargaDivision, compute_varga_position};
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShadbalaConfig {
    #[serde(default = "default_true_sh")] pub double_moon_paksha: bool,
    #[serde(default = "default_true_sh")] pub double_sun_ayana: bool,
    #[serde(default)] pub obliquity_deg: Option<f64>,
    #[serde(default)] pub cap_drishti_60: bool,
}

fn default_true_sh() -> bool { true }

impl Default for ShadbalaConfig {
    fn default() -> Self {
        Self {
            double_moon_paksha: true,
            double_sun_ayana: true,
            obliquity_deg: None,
            cap_drishti_60: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShadbalaRawInput {
    pub lons: [f64; 7],
    pub decs: [f64; 7],
    pub speeds: [f64; 7],
    pub lats: [f64; 7],
    pub asc: f64,
    pub mc: f64,
    pub dsc: f64,
    pub ic: f64,
    pub bhava_madhyas_12: [f64; 12],
    pub is_day: bool,
    pub u_hours_from_midnight: f64,
    pub year_lord: Graha,
    pub month_lord: Graha,
    pub vara_lord: Graha,
    pub hora_lord: Graha,
    pub obliquity_deg: f64,
    #[serde(default)]
    pub span_fraction_0_to_1: Option<f64>,
    #[serde(default)]
    pub jd_ut: Option<f64>,
    #[serde(default)]
    pub ayanamsa_deg: Option<f64>,
    #[serde(default)]
    pub rahu_ketu_lons: Option<[f64; 2]>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GrahaShadbalaBreakdown {
    pub graha: String,
    pub sthana_bala: f64,
    pub uchcha_bala: f64,
    pub saptavargaja_bala: f64,
    pub ojhayugma_bala: f64,
    pub kendradi_bala: f64,
    pub drekkana_bala: f64,
    pub dig_bala: f64,
    pub kala_bala: f64,
    pub natonnata_bala: f64,
    pub paksha_bala: f64,
    pub tribhaga_bala: f64,
    pub vmdh_bala: f64,
    pub ayana_bala: f64,
    pub yuddha_delta: f64,
    pub chesta_bala: f64,
    pub naisargika_bala: f64,
    pub drik_bala: f64,
    pub total_virupas: f64,
    pub total_rupas: f64,
    pub required_rupas: f64,
    pub strength_ratio: f64,
    pub is_strong: bool,
    pub rank: u8,
    pub ishta_phala: f64,
    pub kashta_phala: f64,
    pub vimsopaka_shadvarga: f64,
    pub vimsopaka_saptavarga: f64,
    pub vimsopaka_dashavarga: f64,
    pub vimsopaka_shodashavarga: f64,
    pub baladi_avastha: String,
    pub jagradadi_avastha: String,
    pub deeptadi_avastha: String,
    pub lajjitadi_avasthas: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BhavaBalaEntry {
    pub bhava: u8,
    pub sign_name: String,
    pub lord: String,
    pub madhya_lon: f64,
    pub bhavadhipati_bala: f64,
    pub bhava_digbala: f64,
    pub bhava_drishti_bala: f64,
    pub total_virupas: f64,
    pub total_rupas: f64,
    pub rank: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShadbalaSuiteReport {
    pub grahas: Vec<GrahaShadbalaBreakdown>,
    pub bhavas: Vec<BhavaBalaEntry>,
    pub strongest_graha: String,
    pub weakest_graha: String,
}

fn saptavargaja_strength_pts(g: Graha, lon: f64, d1_signs: &[usize; 7], div: VargaDivision, conv: &VargaConventions) -> f64 {
    let (v_sign, ..) = compute_varga_position(lon, div, conv);
    if div == VargaDivision::D1 && g.is_moolatrikona_d1(lon) {
        return 45.0;
    }
    if g.owns_sign(v_sign) {
        return 30.0;
    }
    let lord = Graha::sign_lord(v_sign);
    match g.panchadha_score(lord, d1_signs) {
        2 => 22.5,
        1 => 15.0,
        0 => 7.5,
        -1 => 3.75,
        _ => 1.875,
    }
}

fn vimsopaka_20_pts(g: Graha, lon: f64, d1_signs: &[usize; 7], div: VargaDivision, conv: &VargaConventions) -> f64 {
    let (v_sign, ..) = compute_varga_position(lon, div, conv);
    if (div == VargaDivision::D1 && g.is_moolatrikona_d1(lon)) || g.owns_sign(v_sign) {
        return 20.0;
    }
    let lord = Graha::sign_lord(v_sign);
    match g.panchadha_score(lord, d1_signs) {
        2 => 18.0,
        1 => 15.0,
        0 => 10.0,
        -1 => 7.0,
        _ => 5.0,
    }
}

/// BPHS Ch. 26 piecewise-linear Drishti value `[0, 60]` before weighting.
pub fn bphs_drik_base(theta_deg: f64) -> f64 {
    let t = mod_360(theta_deg);
    if t < 30.0 {
        0.0
    } else if t < 60.0 {
        (t - 30.0) * 0.5
    } else if t < 90.0 {
        t - 45.0
    } else if t < 120.0 {
        90.0 - 0.5 * t
    } else if t < 150.0 {
        150.0 - t
    } else if t < 180.0 {
        2.0 * (t - 150.0)
    } else if t < 300.0 {
        (300.0 - t) * 0.5
    } else {
        0.0
    }
}

/// Whole-sign Parashari drishti: Mars 4/7/8, Jupiter 5/7/9, Saturn 3/7/10,
/// every other graha the 7th. Used for the sign-level avastha tests.
fn parashari_sign_aspect(g: Graha, src_sign: usize, target_sign: usize) -> bool {
    let h = ((target_sign as i32 - src_sign as i32).rem_euclid(12) as usize) + 1;
    match g {
        Graha::Mars => matches!(h, 4 | 7 | 8),
        Graha::Jupiter => matches!(h, 5 | 7 | 9),
        Graha::Saturn => matches!(h, 3 | 7 | 10),
        _ => h == 7,
    }
}

pub fn planet_drishti_virupas(src: Graha, src_lon: f64, target_lon: f64, cap_60: bool) -> f64 {
    let theta = mod_360(target_lon - src_lon);
    let mut val = bphs_drik_base(theta);
    let extra = match src {
        Graha::Mars if (90.0..120.0).contains(&theta) || (210.0..240.0).contains(&theta) => 15.0,
        Graha::Jupiter if (120.0..150.0).contains(&theta) || (240.0..270.0).contains(&theta) => 30.0,
        Graha::Saturn if (60.0..90.0).contains(&theta) || (270.0..300.0).contains(&theta) => 45.0,
        _ => 0.0,
    };
    val += extra;
    if cap_60 { val.min(60.0) } else { val }
}

pub fn compute_shadbala_raw(input: &ShadbalaRawInput, cfg: &ShadbalaConfig) -> ShadbalaSuiteReport {
    const CONV: VargaConventions = VargaConventions {
        d2: crate::vedic::varga::D2Convention::Parashara,
        d3: crate::vedic::varga::D3Convention::Parashara,
        d24: crate::vedic::varga::D24Convention::ParasharaForward,
        d30: crate::vedic::varga::D30Convention::ParasharaUnequal,
        d60: crate::vedic::varga::D60Convention::ParasharaFromSign,
        d108: crate::vedic::varga::D108Convention::D9OfD12,
        d150: crate::vedic::varga::D150Convention::Equal150,
    };
    const NAISARGIKA: [f64; 7] = [60.0, 60.0 * 6.0 / 7.0, 60.0 * 2.0 / 7.0, 60.0 * 4.0 / 7.0, 60.0 * 5.0 / 7.0, 60.0 * 5.0 / 7.0 * 1.2, 60.0 / 7.0];
    // Wait: Sun 60, Moon 51.42857, Venus 42.85714, Jupiter 34.28571, Mercury 25.71429, Mars 17.14286, Saturn 8.57143
    let naisargika = |g: Graha| -> f64 {
        match g {
            Graha::Sun => 60.0,
            Graha::Moon => 60.0 * 6.0 / 7.0,
            Graha::Venus => 60.0 * 5.0 / 7.0,
            Graha::Jupiter => 60.0 * 4.0 / 7.0,
            Graha::Mercury => 60.0 * 3.0 / 7.0,
            Graha::Mars => 60.0 * 2.0 / 7.0,
            Graha::Saturn => 60.0 / 7.0,
        }
    };
    let required = |g: Graha| -> f64 {
        match g {
            Graha::Sun => 6.5, Graha::Moon => 6.0, Graha::Mars => 5.0,
            Graha::Mercury => 7.0, Graha::Jupiter => 6.5, Graha::Venus => 5.5, Graha::Saturn => 5.0,
        }
    };
    let _ = NAISARGIKA;

    let mut d1_signs = [0usize; 7];
    for g in Graha::ALL {
        d1_signs[g.idx()] = ((mod_360(input.lons[g.idx()]) / 30.0).floor() as usize) % 12;
    }

    let asc_sign = ((mod_360(input.asc) / 30.0).floor() as usize) % 12;
    let eps = cfg.obliquity_deg.unwrap_or(input.obliquity_deg).clamp(20.0, 26.0);
    let moon_sun_sep = shortest_separation_deg(input.lons[Graha::Moon.idx()], input.lons[Graha::Sun.idx()]);
    let paksha_p = moon_sun_sep / 3.0; // [0, 60]

    // Benefic nature (Moon waxing P >= 30 or Shukla? Moon-Sun in [0..180) is waxing)
    let moon_waxing = mod_360(input.lons[Graha::Moon.idx()] - input.lons[Graha::Sun.idx()]) < 180.0;

    let mut uchcha = [0.0f64; 7];
    let mut saptavargaja = [0.0f64; 7];
    let mut ojhayugma = [0.0f64; 7];
    let mut kendradi = [0.0f64; 7];
    let mut drekkana = [0.0f64; 7];
    let mut sthana = [0.0f64; 7];
    let mut dig = [0.0f64; 7];
    let mut natonnata = [0.0f64; 7];
    let mut paksha = [0.0f64; 7];
    let mut tribhaga = [0.0f64; 7];
    let mut vmdh = [0.0f64; 7];
    let mut ayana_raw = [0.0f64; 7];
    let mut ayana_kala = [0.0f64; 7];
    let mut chesta = [0.0f64; 7];

    for g in Graha::ALL {
        let i = g.idx();
        let lon = mod_360(input.lons[i]);
        let s1 = d1_signs[i];

        uchcha[i] = shortest_separation_deg(lon, g.debilitation_deg()) / 3.0;
        let mut sapta = 0.0;
        for div in VargaDivision::SAPTAVARGA_7 {
            sapta += saptavargaja_strength_pts(g, lon, &d1_signs, div, &CONV);
        }
        saptavargaja[i] = sapta;

        let s9 = compute_varga_position(lon, VargaDivision::D9, &CONV).0;
        let wants_even = matches!(g, Graha::Moon | Graha::Venus);
        let mut ojh = 0.0;
        if s1.is_multiple_of(2) != wants_even { ojh += 15.0; }
        if s9.is_multiple_of(2) != wants_even { ojh += 15.0; }
        ojhayugma[i] = ojh;

        let house = ((s1 as i32 - asc_sign as i32).rem_euclid(12)) + 1;
        kendradi[i] = match house {
            1 | 4 | 7 | 10 => 60.0,
            2 | 5 | 8 | 11 => 30.0,
            _ => 15.0,
        };

        let decan = ((lon % 30.0) / 10.0).floor() as usize;
        drekkana[i] = match (g, decan) {
            (Graha::Sun | Graha::Mars | Graha::Jupiter, 0)
            | (Graha::Mercury | Graha::Saturn, 1)
            | (Graha::Moon | Graha::Venus, 2) => 15.0,
            _ => 0.0,
        };
        sthana[i] = uchcha[i] + saptavargaja[i] + ojhayugma[i] + kendradi[i] + drekkana[i];

        let zero_cusp = match g {
            Graha::Jupiter | Graha::Mercury => input.dsc,
            Graha::Moon | Graha::Venus => input.mc,
            Graha::Saturn => input.asc,
            Graha::Sun | Graha::Mars => input.ic,
        };
        dig[i] = shortest_separation_deg(lon, zero_cusp) / 3.0;

        let u_h = input.u_hours_from_midnight.clamp(0.0, 12.0);
        natonnata[i] = match g {
            Graha::Sun | Graha::Jupiter | Graha::Venus => 5.0 * u_h,
            Graha::Moon | Graha::Mars | Graha::Saturn => 60.0 - 5.0 * u_h,
            Graha::Mercury => 60.0,
        };

        let is_ben = matches!(g, Graha::Jupiter | Graha::Venus)
            || (g == Graha::Moon && moon_waxing)
            || g == Graha::Mercury;
        paksha[i] = if g == Graha::Moon {
            if cfg.double_moon_paksha { 2.0 * paksha_p } else { paksha_p }
        } else if is_ben {
            paksha_p
        } else {
            60.0 - paksha_p
        };

        // Tribhaga (BPHS Ch. 27.14-15): Jupiter always 60; day thirds [Mercury, Sun, Saturn], night thirds [Moon, Venus, Mars]
        if g == Graha::Jupiter {
            tribhaga[i] = 60.0;
        } else {
            let third = if let Some(frac) = input.span_fraction_0_to_1 {
                ((frac.clamp(0.0, 0.999999)) * 3.0).floor() as usize
            } else if input.is_day {
                if u_h < 4.0 { 2 } else if u_h < 8.0 { 0 } else { 1 }
            } else if u_h < 4.0 {
                0
            } else if u_h < 8.0 {
                1
            } else {
                2
            };
            let ruler = if input.is_day {
                [Graha::Mercury, Graha::Sun, Graha::Saturn][third]
            } else {
                [Graha::Moon, Graha::Venus, Graha::Mars][third]
            };
            tribhaga[i] = if g == ruler { 60.0 } else { 0.0 };
        }

        let mut vb = 0.0;
        if input.year_lord == g { vb += 15.0; }
        if input.month_lord == g { vb += 30.0; }
        if input.vara_lord == g { vb += 45.0; }
        if input.hora_lord == g { vb += 60.0; }
        vmdh[i] = vb;

        let dec = input.decs[i];
        let signed_d = match g {
            Graha::Sun | Graha::Mars | Graha::Jupiter | Graha::Venus => dec,
            Graha::Moon | Graha::Saturn => -dec,
            Graha::Mercury => dec.abs(),
        };
        let ay = ((eps + signed_d) * 60.0 / (2.0 * eps)).clamp(0.0, 60.0);
        ayana_raw[i] = ay;
        ayana_kala[i] = if g == Graha::Sun && cfg.double_sun_ayana { 2.0 * ay } else { ay };

        chesta[i] = match g {
            Graha::Sun => ayana_raw[0],
            Graha::Moon => paksha_p,
            _ => {
                if let Some(jd) = input.jd_ut {
                    // BPHS Chesta Kendra = |Sighrochcha - circular_midpoint(mean_lon, true_lon)| / 3
                    let d = jd - 2451545.0;
                    let aya = input.ayanamsa_deg.unwrap_or(0.0);
                    let mean_sun = mod_360(280.46646 + 0.98564736 * d - aya);
                    let mean_helio = match g {
                        Graha::Mercury => mod_360(252.250906 + 4.09233445 * d - aya),
                        Graha::Venus => mod_360(181.979801 + 1.60213034 * d - aya),
                        Graha::Mars => mod_360(355.433000 + 0.52403295 * d - aya),
                        Graha::Jupiter => mod_360(34.351519 + 0.08309121 * d - aya),
                        _ => mod_360(50.077444 + 0.03345965 * d - aya),
                    };
                    let (mean_sid, sighra_sid) = match g {
                        Graha::Mercury | Graha::Venus => (mean_sun, mean_helio),
                        _ => (mean_helio, mean_sun),
                    };
                    let mid_lon = mod_360(mean_sid + signed_angle_diff_deg(lon, mean_sid) * 0.5);
                    shortest_separation_deg(sighra_sid, mid_lon) / 3.0
                } else {
                    let sp = input.speeds[i];
                    if sp < 0.0 {
                        60.0
                    } else {
                        let max_direct = match g {
                            Graha::Mars => 0.79,
                            Graha::Mercury => 2.20,
                            Graha::Jupiter => 0.24,
                            Graha::Venus => 1.26,
                            _ => 0.13,
                        };
                        45.0 * (1.0 - (sp / max_direct).clamp(0.0, 1.0))
                    }
                }
            }
        };
    }

    // Graha Yuddha between Tara planets (Mars..Saturn) < 1° using Bimba disc diameter difference (arcsec)
    let disc_arcsec = |g: Graha| -> f64 {
        match g {
            Graha::Mars => 9.4,
            Graha::Mercury => 6.6,
            Graha::Jupiter => 190.4,
            Graha::Venus => 16.6,
            _ => 158.0,
        }
    };
    let mut yuddha = [0.0f64; 7];
    let taras = [Graha::Mars, Graha::Mercury, Graha::Jupiter, Graha::Venus, Graha::Saturn];
    for a_i in 0..taras.len() {
        for b_i in (a_i + 1)..taras.len() {
            let ga = taras[a_i];
            let gb = taras[b_i];
            let sep = shortest_separation_deg(input.lons[ga.idx()], input.lons[gb.idx()]);
            if sep < 1.0 {
                let tri_a = sthana[ga.idx()] + dig[ga.idx()] + natonnata[ga.idx()] + paksha[ga.idx()] + tribhaga[ga.idx()] + vmdh[ga.idx()] + ayana_kala[ga.idx()];
                let tri_b = sthana[gb.idx()] + dig[gb.idx()] + natonnata[gb.idx()] + paksha[gb.idx()] + tribhaga[gb.idx()] + vmdh[gb.idx()] + ayana_kala[gb.idx()];
                let diff_arcsec = (disc_arcsec(ga) - disc_arcsec(gb)).abs().max(0.1);
                let transfer = (tri_a - tri_b).abs() / diff_arcsec;
                if input.lats[ga.idx()] >= input.lats[gb.idx()] {
                    yuddha[ga.idx()] += transfer;
                    yuddha[gb.idx()] -= transfer;
                } else {
                    yuddha[gb.idx()] += transfer;
                    yuddha[ga.idx()] -= transfer;
                }
            }
        }
    }

    // Drik Bala
    let mut drik = [0.0f64; 7];
    for tgt in Graha::ALL {
        let mut net = 0.0;
        for src in Graha::ALL {
            if src == tgt { continue; }
            let val = planet_drishti_virupas(src, input.lons[src.idx()], input.lons[tgt.idx()], cfg.cap_drishti_60);
            let is_src_ben = matches!(src, Graha::Jupiter | Graha::Venus | Graha::Mercury)
                || (src == Graha::Moon && moon_waxing);
            net += if is_src_ben { 0.25 * val } else { -0.25 * val };
        }
        drik[tgt.idx()] = net;
    }

    let mut totals = [0.0f64; 7];
    for g in Graha::ALL {
        let i = g.idx();
        let kala = natonnata[i] + paksha[i] + tribhaga[i] + vmdh[i] + ayana_kala[i] + yuddha[i];
        totals[i] = sthana[i] + dig[i] + kala + chesta[i] + naisargika(g) + drik[i];
    }

    let mut order: Vec<usize> = (0..7).collect();
    order.sort_by(|&a, &b| totals[b].partial_cmp(&totals[a]).unwrap_or(std::cmp::Ordering::Equal));
    let mut ranks = [1u8; 7];
    for (r, &idx) in order.iter().enumerate() {
        ranks[idx] = (r + 1) as u8;
    }

    const VIM_6: &[(VargaDivision, f64)] = &[
        (VargaDivision::D1, 6.0), (VargaDivision::D2, 2.0), (VargaDivision::D3, 4.0),
        (VargaDivision::D9, 5.0), (VargaDivision::D12, 2.0), (VargaDivision::D30, 1.0),
    ];
    const VIM_7: &[(VargaDivision, f64)] = &[
        (VargaDivision::D1, 5.0), (VargaDivision::D2, 2.0), (VargaDivision::D3, 3.0),
        (VargaDivision::D7, 2.5), (VargaDivision::D9, 4.5), (VargaDivision::D12, 2.0), (VargaDivision::D30, 1.0),
    ];
    const VIM_10: &[(VargaDivision, f64)] = &[
        (VargaDivision::D1, 3.0), (VargaDivision::D2, 1.5), (VargaDivision::D3, 1.5), (VargaDivision::D7, 1.5),
        (VargaDivision::D9, 1.5), (VargaDivision::D10, 1.5), (VargaDivision::D12, 1.5),
        (VargaDivision::D16, 1.5), (VargaDivision::D30, 1.5), (VargaDivision::D60, 5.0),
    ];
    const VIM_16: &[(VargaDivision, f64)] = &[
        (VargaDivision::D1, 3.5), (VargaDivision::D2, 1.0), (VargaDivision::D3, 1.0), (VargaDivision::D4, 0.5),
        (VargaDivision::D7, 0.5), (VargaDivision::D9, 3.0), (VargaDivision::D10, 0.5), (VargaDivision::D12, 0.5),
        (VargaDivision::D16, 2.0), (VargaDivision::D20, 0.5), (VargaDivision::D24, 0.5), (VargaDivision::D27, 0.5),
        (VargaDivision::D30, 1.0), (VargaDivision::D40, 0.5), (VargaDivision::D45, 0.5), (VargaDivision::D60, 4.0),
    ];

    let calc_vim = |g: Graha, lon: f64, spec: &[(VargaDivision, f64)]| -> f64 {
        spec.iter().map(|&(d, w)| vimsopaka_20_pts(g, lon, &d1_signs, d, &CONV) * w).sum::<f64>() / 20.0
    };

    let mut grahas = Vec::with_capacity(7);
    for g in Graha::ALL {
        let i = g.idx();
        let lon = mod_360(input.lons[i]);
        let d_deg = lon % 30.0;
        let is_odd = d1_signs[i].is_multiple_of(2);
        let q = (d_deg / 6.0).floor().min(4.0) as usize;
        let baladi_names = ["Bala", "Kumara", "Yuva", "Vriddha", "Mrita"];
        let baladi = baladi_names[if is_odd { q } else { 4 - q }].to_string();

        let p_lord_score = g.panchadha_score(Graha::sign_lord(d1_signs[i]), &d1_signs);
        let jagradadi = if g.is_moolatrikona_d1(lon) || g.owns_sign(d1_signs[i]) || g.exalt_sign() == d1_signs[i] {
            "Jagrat"
        } else if g.debil_sign() == d1_signs[i] || p_lord_score < 0 {
            "Sushupta"
        } else {
            "Swapna"
        }.to_string();

        let deeptadi = if g.exalt_sign() == d1_signs[i] {
            "Deepta"
        } else if g.owns_sign(d1_signs[i]) || g.is_moolatrikona_d1(lon) {
            "Swastha"
        } else if g.debil_sign() == d1_signs[i] {
            "Khala"
        } else if g != Graha::Sun && shortest_separation_deg(lon, input.lons[0]) < g.combustion_orb(input.speeds[i] < 0.0) {
            "Vikala"
        } else {
            match p_lord_score {
                2 => "Mudita",
                1 => "Shanta",
                0 => "Deena",
                _ => "Duhkhita",
            }
        }.to_string();

        let h_rel = ((d1_signs[i] as i32 - asc_sign as i32).rem_euclid(12)) + 1;
        let mut laj = Vec::new();
        let malefic_conj_5 = h_rel == 5 && (
            (0..=6).any(|o| o != i && d1_signs[o] == d1_signs[i] && matches!(Graha::ALL[o], Graha::Sun | Graha::Mars | Graha::Saturn))
            || input.rahu_ketu_lons.is_some_and(|[r, k]| {
                let rs = ((mod_360(r) / 30.0).floor() as usize) % 12;
                let ks = ((mod_360(k) / 30.0).floor() as usize) % 12;
                rs == d1_signs[i] || ks == d1_signs[i]
            })
        );
        if malefic_conj_5 {
            laj.push("Lajjita".to_string());
        }
        if g.exalt_sign() == d1_signs[i] || g.is_moolatrikona_d1(lon) {
            laj.push("Garvita".to_string());
        }

        // BPHS Lajjitadi set: Kshudhita (enemy sign or Saturn's company),
        // Mudita (friendly sign or benefic company), Trushita (a watery sign
        // receiving only malefic rays) and Kshobhita (Sun with a malefic).
        let malefic_company = (0..7).any(|o| {
            o != i
                && d1_signs[o] == d1_signs[i]
                && matches!(Graha::ALL[o], Graha::Sun | Graha::Mars | Graha::Saturn)
        });
        let benefic_company = (0..7).any(|o| {
            o != i
                && d1_signs[o] == d1_signs[i]
                && matches!(Graha::ALL[o], Graha::Moon | Graha::Mercury | Graha::Jupiter | Graha::Venus)
        });
        let malefic_drishti = [Graha::Sun, Graha::Mars, Graha::Saturn]
            .iter()
            .any(|&m| m != g && parashari_sign_aspect(m, d1_signs[m.idx()], d1_signs[i]));
        let benefic_drishti = [Graha::Moon, Graha::Mercury, Graha::Jupiter, Graha::Venus]
            .iter()
            .any(|&b| b != g && parashari_sign_aspect(b, d1_signs[b.idx()], d1_signs[i]));
        let saturn_company = g != Graha::Saturn && d1_signs[Graha::Saturn.idx()] == d1_signs[i];
        if p_lord_score < 0 || saturn_company {
            laj.push("Kshudhita".to_string());
        }
        if p_lord_score > 0 || benefic_company {
            laj.push("Mudita".to_string());
        }
        let watery = matches!(d1_signs[i], 3 | 7 | 11);
        if watery && (malefic_drishti || malefic_company) && !benefic_drishti && !benefic_company {
            laj.push("Trushita".to_string());
        }
        let sun_malefic_company = g != Graha::Sun
            && d1_signs[Graha::Sun.idx()] == d1_signs[i]
            && (0..7).any(|o| {
                o != i
                    && o != Graha::Sun.idx()
                    && d1_signs[o] == d1_signs[i]
                    && matches!(Graha::ALL[o], Graha::Mars | Graha::Saturn)
            });
        if sun_malefic_company {
            laj.push("Kshobhita".to_string());
        }

        let u_val = uchcha[i].clamp(0.0, 60.0);
        let c_val = chesta[i].clamp(0.0, 60.0);
        let ishta = (u_val * c_val).sqrt();
        let kashta = ((60.0 - u_val) * (60.0 - c_val)).sqrt();
        let rupas = totals[i] / 60.0;
        let req = required(g);

        grahas.push(GrahaShadbalaBreakdown {
            graha: g.name().to_string(),
            sthana_bala: sthana[i],
            uchcha_bala: uchcha[i],
            saptavargaja_bala: saptavargaja[i],
            ojhayugma_bala: ojhayugma[i],
            kendradi_bala: kendradi[i],
            drekkana_bala: drekkana[i],
            dig_bala: dig[i],
            kala_bala: natonnata[i] + paksha[i] + tribhaga[i] + vmdh[i] + ayana_kala[i] + yuddha[i],
            natonnata_bala: natonnata[i],
            paksha_bala: paksha[i],
            tribhaga_bala: tribhaga[i],
            vmdh_bala: vmdh[i],
            ayana_bala: ayana_kala[i],
            yuddha_delta: yuddha[i],
            chesta_bala: chesta[i],
            naisargika_bala: naisargika(g),
            drik_bala: drik[i],
            total_virupas: totals[i],
            total_rupas: rupas,
            required_rupas: req,
            strength_ratio: rupas / req,
            is_strong: rupas >= req,
            rank: ranks[i],
            ishta_phala: ishta,
            kashta_phala: kashta,
            vimsopaka_shadvarga: calc_vim(g, lon, VIM_6),
            vimsopaka_saptavarga: calc_vim(g, lon, VIM_7),
            vimsopaka_dashavarga: calc_vim(g, lon, VIM_10),
            vimsopaka_shodashavarga: calc_vim(g, lon, VIM_16),
            baladi_avastha: baladi,
            jagradadi_avastha: jagradadi,
            deeptadi_avastha: deeptadi,
            lajjitadi_avasthas: laj,
        });
    }

    // Bhava Bala (1..12)
    let mut bhava_raws = Vec::with_capacity(12);
    for (b_idx, &madhya) in input.bhava_madhyas_12.iter().enumerate() {
        let m_norm = mod_360(madhya);
        let b_sign = ((m_norm / 30.0).floor() as usize) % 12;
        let lord = Graha::sign_lord(b_sign);
        let lord_bala = totals[lord.idx()];
        let h_num = b_idx + 1;
        // Sign Rashi Bhava Digbala (BPHS Ch. 27.27):
        // Nara {Gem,Vir,Lib,Aqu,Sag 0..15} Peak=1; Jalacara {Can,Pis,Cap 15..30} Peak=4;
        // Keeta {Sco} Peak=7; Chatushpada {Ari,Tau,Leo,Sag 15..30,Cap 0..15} Peak=10
        let peak_h: i32 = match (b_sign, m_norm % 30.0) {
            (2 | 5 | 6 | 10, _) => 1,
            (8, d) if d < 15.0 => 1,
            (3 | 11, _) => 4,
            (9, d) if d >= 15.0 => 4,
            (7, _) => 7,
            _ => 10,
        };
        let delta_h = ((h_num as i32 - peak_h).abs()).min(12 - (h_num as i32 - peak_h).abs());
        let dig_b = 60.0 - 10.0 * (delta_h as f64);

        let mut drishti_b = 0.0;
        for src in Graha::ALL {
            let v = planet_drishti_virupas(src, input.lons[src.idx()], m_norm, cfg.cap_drishti_60);
            let weight = match src {
                Graha::Jupiter | Graha::Mercury => 1.0,
                Graha::Moon if moon_waxing => 0.25,
                Graha::Venus => 0.25,
                _ => -0.25,
            };
            drishti_b += weight * v;
        }
        bhava_raws.push((h_num as u8, b_sign, lord, m_norm, lord_bala, dig_b, drishti_b, lord_bala + dig_b + drishti_b));
    }

    let mut b_ord: Vec<usize> = (0..12).collect();
    b_ord.sort_by(|&a, &b| bhava_raws[b].7.partial_cmp(&bhava_raws[a].7).unwrap_or(std::cmp::Ordering::Equal));
    let mut b_ranks = [1u8; 12];
    for (r, &bi) in b_ord.iter().enumerate() { b_ranks[bi] = (r + 1) as u8; }

    let bhavas = bhava_raws.into_iter().enumerate().map(|(bi, (bhava, b_sign, lord, madhya_lon, bhip, bdig, bdris, tot))| {
        BhavaBalaEntry {
            bhava,
            sign_name: SIGN_NAMES[b_sign].to_string(),
            lord: lord.name().to_string(),
            madhya_lon,
            bhavadhipati_bala: bhip,
            bhava_digbala: bdig,
            bhava_drishti_bala: bdris,
            total_virupas: tot,
            total_rupas: tot / 60.0,
            rank: b_ranks[bi],
        }
    }).collect();

    ShadbalaSuiteReport {
        strongest_graha: Graha::ALL[order[0]].name().to_string(),
        weakest_graha: Graha::ALL[order[6]].name().to_string(),
        grahas,
        bhavas,
    }
}

pub fn compute_shadbala_from_analysis(analysis: &FullChartAnalysis, cfg: &ShadbalaConfig) -> Result<ShadbalaSuiteReport, String> {
    let mut lons = [0.0f64; 7];
    let mut decs = [0.0f64; 7];
    let mut speeds = [0.0f64; 7];
    let mut lats = [0.0f64; 7];
    for g in Graha::ALL {
        let p = analysis
            .planets
            .iter()
            .find(|pl| pl.id == g.body_id())
            .ok_or_else(|| format!("Shadbala requires classical planet {}", g.name()))?;
        lons[g.idx()] = p.lon;
        decs[g.idx()] = p.dec;
        speeds[g.idx()] = p.speed_lon;
        lats[g.idx()] = p.lat;
    }

    let bhava_madhyas_12: [f64; 12] = if let Some(ref bm) = analysis.bhava_madhyas
        && bm.len() >= 13
    {
        std::array::from_fn(|i| bm[i + 1])
    } else {
        // Compute Sripati Bhava Madhyas cleanly if chart used Whole Sign or Placidus
        let _guard = laminar_one::sidereal::ScopedStateGuard::reset_on_drop();
        let mut cusps = [0.0f64; 13];
        let mut ascmc = [0.0f64; 10];
        let mut csp = [0.0f64; 13];
        let mut asp = [0.0f64; 10];
        let mut serr = [0 as c_char; 256];
        let sri_cusps = unsafe {
            swe_set_sid_mode(1, 0.0, 0.0);
            let rc = swe_houses_ex2(
                analysis.jd_ut, SEFLG_SWIEPH as i32, analysis.lat, analysis.lon, b'S' as i32,
                cusps.as_mut_ptr(), ascmc.as_mut_ptr(), csp.as_mut_ptr(), asp.as_mut_ptr(), serr.as_mut_ptr(),
            );
            rc >= 0
        };
        if sri_cusps {
            std::array::from_fn(|i| mod_360(cusps[i + 1] - analysis.ayanamsa_deg))
        } else {
            std::array::from_fn(|i| mod_360(analysis.asc + (i as f64) * 30.0))
        }
    };

    let mut u_hours = ((analysis.jd_ut - analysis.jd_ut.floor()) * 24.0 + analysis.lon / 15.0 + 12.0).rem_euclid(24.0);
    if u_hours > 12.0 { u_hours = 24.0 - u_hours; }

    let conv = RiseSetConvention::DiscCenterGeometric;
    let (mut sr_opt, mut ss_opt, mut nsr_opt) = (None, None, None);
    let prev_sr = compute_rise_set_ut(analysis.jd_ut - 1.25, SE_SUN as i32, analysis.lat, analysis.lon, 0.0, true, conv);
    if let RiseTransOutcome::Event { jd_ut: mut sr } = prev_sr {
        for _ in 0..2 {
            if let RiseTransOutcome::Event { jd_ut: cand } = compute_rise_set_ut(sr + 0.08, SE_SUN as i32, analysis.lat, analysis.lon, 0.0, true, conv) {
                if cand <= analysis.jd_ut {
                    sr = cand;
                } else {
                    if let RiseTransOutcome::Event { jd_ut: ss } = compute_rise_set_ut(sr + 0.01, SE_SUN as i32, analysis.lat, analysis.lon, 0.0, false, conv) {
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

    const VARA_GRAHAS: [Graha; 7] = [
        Graha::Sun, Graha::Moon, Graha::Mars, Graha::Mercury, Graha::Jupiter, Graha::Venus, Graha::Saturn,
    ];
    const CHALDEAN_GRAHAS: [Graha; 7] = [
        Graha::Sun, Graha::Venus, Graha::Mercury, Graha::Moon, Graha::Saturn, Graha::Jupiter, Graha::Mars,
    ];
    let solar_jdn = |jd: f64| -> i64 { (jd + analysis.lon / 360.0 + 0.5).floor() as i64 };
    let anchor_jd = sr_opt.unwrap_or(analysis.jd_ut);
    let anchor_jdn = solar_jdn(anchor_jd);
    let vara_wd = (anchor_jdn + 1).rem_euclid(7) as usize;
    let vara_lord = VARA_GRAHAS[vara_wd];
    // Kaliyuga epoch (JD 588465.5, Friday = 5) Savana year (360d) & month (30d) weekday lords
    let ahargana = (anchor_jdn - 588465).max(0);
    let year_wd = (5 + (ahargana / 360) * 360).rem_euclid(7) as usize;
    let month_wd = (5 + (ahargana / 30) * 30).rem_euclid(7) as usize;
    let year_lord = VARA_GRAHAS[year_wd];
    let month_lord = VARA_GRAHAS[month_wd];

    let (eff_is_day, span_fraction, hora_lord) = if let (Some(sr), Some(ss), Some(nsr)) = (sr_opt, ss_opt, nsr_opt) {
        let is_day = analysis.jd_ut >= sr && analysis.jd_ut < ss;
        let frac = if is_day {
            ((analysis.jd_ut - sr) / (ss - sr)).clamp(0.0, 0.999999)
        } else {
            ((analysis.jd_ut - ss) / (nsr - ss)).clamp(0.0, 0.999999)
        };
        let h_idx = if is_day {
            (frac * 12.0).floor() as usize
        } else {
            12 + (frac * 12.0).floor() as usize
        };
        let day_start = CHALDEAN_GRAHAS.iter().position(|&g| g == vara_lord).unwrap_or(0);
        (is_day, Some(frac), CHALDEAN_GRAHAS[(day_start + h_idx) % 7])
    } else {
        (analysis.is_day_chart, None, vara_lord)
    };

    let rahu_lon_opt = analysis
        .planets
        .iter()
        .find(|p| {
            p.id == SE_TRUE_NODE as i32
                || p.id == SE_MEAN_NODE as i32
                || matches!(p.name.to_ascii_lowercase().as_str(), "rahu" | "north node" | "true node" | "mean node")
        })
        .map(|p| mod_360(p.lon));
    let rahu_ketu_lons = rahu_lon_opt.map(|r| [r, mod_360(r + 180.0)]);

    let raw = ShadbalaRawInput {
        lons,
        decs,
        speeds,
        lats,
        asc: analysis.asc,
        mc: analysis.mc,
        dsc: analysis.dsc,
        ic: analysis.ic,
        bhava_madhyas_12,
        is_day: eff_is_day,
        u_hours_from_midnight: u_hours,
        year_lord,
        month_lord,
        vara_lord,
        hora_lord,
        obliquity_deg: analysis.true_obliquity_deg,
        span_fraction_0_to_1: span_fraction,
        jd_ut: Some(analysis.jd_ut),
        ayanamsa_deg: Some(analysis.ayanamsa_deg),
        rahu_ketu_lons,
    };
    Ok(compute_shadbala_raw(&raw, cfg))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tv1_shadbala_uchcha_dig_paksha_match_exact_golden() {
        let mut raw = ShadbalaRawInput {
            lons: [224.4375, 314.4375, 17.25, 238.75, 104.25, 186.5, 281.75],
            decs: [-16.0, -16.0, 6.0, -20.0, 22.0, -2.0, -22.0],
            speeds: [1.0, 13.0, 0.5, 1.4, 0.2, 1.2, 0.1],
            lats: [0.0; 7],
            asc: 112.5,
            mc: 22.5,
            dsc: 292.5,
            ic: 202.5,
            bhava_madhyas_12: std::array::from_fn(|i| mod_360(112.5 + (i as f64) * 30.0)),
            is_day: true,
            u_hours_from_midnight: 10.5,
            year_lord: Graha::Jupiter,
            month_lord: Graha::Jupiter,
            vara_lord: Graha::Jupiter,
            hora_lord: Graha::Jupiter,
            obliquity_deg: 23.45,
            span_fraction_0_to_1: None,
            jd_ut: None,
            ayanamsa_deg: None,
            rahu_ketu_lons: None,
        };
        let _ = &mut raw;
        let rep = compute_shadbala_raw(&raw, &ShadbalaConfig::default());
        let expected_uchcha = [11.4792, 33.8125, 33.5833, 35.4167, 56.9167, 3.1667, 32.7500];
        let expected_dig = [7.3125, 22.6875, 58.2500, 17.9167, 57.2500, 54.6667, 56.4167];
        for (i, g) in rep.grahas.iter().enumerate() {
            assert!((g.uchcha_bala - expected_uchcha[i]).abs() < 1e-3, "uchcha {i}: {}", g.uchcha_bala);
            assert!((g.dig_bala - expected_dig[i]).abs() < 1e-3, "dig {i}: {}", g.dig_bala);
        }
        assert!((rep.grahas[0].paksha_bala - 30.0).abs() < 1e-4);
        assert!((rep.grahas[1].paksha_bala - 60.0).abs() < 1e-4);
        assert!((rep.grahas[2].paksha_bala - 30.0).abs() < 1e-4);
    }

    #[test]
    fn tv2_shadbala_and_timing_sanity() {
        let raw = ShadbalaRawInput {
            lons: [190.0, 44.0, 298.0, 185.0, 275.0, 219.0, 200.0],
            decs: [-4.0, 16.0, -21.0, -2.0, -23.0, -14.0, -8.0],
            speeds: [1.0, 13.0, 0.5, 1.4, 0.1, 1.1, 0.05],
            lats: [0.0; 7],
            asc: 21.0,
            mc: 291.0,
            dsc: 201.0,
            ic: 111.0,
            bhava_madhyas_12: std::array::from_fn(|i| mod_360(21.0 + (i as f64) * 30.0)),
            is_day: false,
            u_hours_from_midnight: 2.0,
            year_lord: Graha::Saturn,
            month_lord: Graha::Saturn,
            vara_lord: Graha::Saturn,
            hora_lord: Graha::Saturn,
            obliquity_deg: 23.45,
            span_fraction_0_to_1: None,
            jd_ut: None,
            ayanamsa_deg: None,
            rahu_ketu_lons: None,
        };
        let t0 = std::time::Instant::now();
        let rep = compute_shadbala_raw(&raw, &ShadbalaConfig::default());
        let elapsed_us = t0.elapsed().as_micros();
        assert!(elapsed_us < 10_000, "debug elapsed={elapsed_us}us");
        // Sun=deep neecha (0.0), Mars=deep uchcha (60.0), Jupiter=deep neecha (0.0), Saturn=deep uchcha (60.0)
        assert!(rep.grahas[0].uchcha_bala < 1e-6);
        assert!((rep.grahas[2].uchcha_bala - 60.0).abs() < 1e-6);
        assert!(rep.grahas[4].uchcha_bala < 1e-6);
        assert!((rep.grahas[6].uchcha_bala - 60.0).abs() < 1e-6);
    }

    #[test]
    fn lajjitadi_extended_avasthas_trushita_kshobhita_and_kshudhita() {
        let input = |lons: [f64; 7]| ShadbalaRawInput {
            lons,
            decs: [0.0; 7],
            speeds: [1.0, 13.0, 0.5, 1.2, 0.08, 1.1, 0.03],
            lats: [0.0; 7],
            asc: 0.0,
            mc: 270.0,
            dsc: 180.0,
            ic: 90.0,
            bhava_madhyas_12: [245.0, 275.0, 305.0, 290.0, 5.0, 35.0, 65.0, 95.0, 125.0, 155.0, 185.0, 215.0],
            is_day: true,
            u_hours_from_midnight: 7.0,
            year_lord: Graha::Sun,
            month_lord: Graha::Moon,
            vara_lord: Graha::Mercury,
            hora_lord: Graha::Saturn,
            obliquity_deg: 23.44,
            span_fraction_0_to_1: Some(0.1),
            jd_ut: None,
            ayanamsa_deg: None,
            rahu_ketu_lons: None,
        };
        let rep = |lons: [f64; 7]| compute_shadbala_raw(&input(lons), &ShadbalaConfig::default());

        // Moon in Cancer receives only malefic rays (Mars 4th, Sun 7th): Trushita.
        let t = rep([300.0, 100.0, 10.0, 50.0, 130.0, 70.0, 200.0]);
        assert!(t.grahas[Graha::Moon.idx()]
            .lajjitadi_avasthas
            .iter()
            .any(|a| a == "Trushita"));

        // Moon with the Sun and Mars in Aries: Kshobhita.
        let k = rep([15.0, 10.0, 20.0, 50.0, 130.0, 70.0, 200.0]);
        assert!(k.grahas[Graha::Moon.idx()]
            .lajjitadi_avasthas
            .iter()
            .any(|a| a == "Kshobhita"));

        // Mercury joins Saturn in Aquarius: Kshudhita, even without an enemy sign.
        let s = rep([300.0, 100.0, 10.0, 310.0, 130.0, 70.0, 315.0]);
        assert!(s.grahas[Graha::Mercury.idx()]
            .lajjitadi_avasthas
            .iter()
            .any(|a| a == "Kshudhita"));
    }

    #[test]
    fn batch_d_tribhaga_yuddha_bhava_digbala_avastha_and_vmdh_regression() {
        // 1. Tribhaga exact 1/3 day/night fractions (never 20.0 simultaneous, never Saturn all day)
        let mut base = ShadbalaRawInput {
            lons: [100.0, 200.0, 100.2, 50.0, 150.0, 250.0, 300.0],
            decs: [0.0; 7],
            speeds: [1.0, 13.0, 0.5, 1.2, 0.08, 1.1, 0.03],
            lats: [0.0; 7], // Equal latitudes for Mars & Sun (Mars vs Venus/Merc test below)
            asc: 0.0,
            mc: 270.0,
            dsc: 180.0,
            ic: 90.0,
            // H1 in Sagittarius < 15° (peak=1 -> 60), H4 in Capricorn >= 15° (peak=4 -> 60)
            bhava_madhyas_12: [245.0, 275.0, 305.0, 290.0, 5.0, 35.0, 65.0, 95.0, 125.0, 155.0, 185.0, 215.0],
            is_day: true,
            u_hours_from_midnight: 7.0,
            year_lord: Graha::Sun,
            month_lord: Graha::Moon,
            vara_lord: Graha::Mercury,
            hora_lord: Graha::Saturn,
            obliquity_deg: 23.44,
            span_fraction_0_to_1: Some(0.1), // Day 1st third -> Mercury=60, Jupiter=60, Saturn=0
            jd_ut: None,
            ayanamsa_deg: None,
            rahu_ketu_lons: None,
        };
        let r1 = compute_shadbala_raw(&base, &ShadbalaConfig::default());
        assert!((r1.grahas[Graha::Mercury.idx()].tribhaga_bala - 60.0).abs() < 1e-6);
        assert!((r1.grahas[Graha::Jupiter.idx()].tribhaga_bala - 60.0).abs() < 1e-6);
        assert!(r1.grahas[Graha::Saturn.idx()].tribhaga_bala < 1e-6);
        assert!((r1.bhavas[0].bhava_digbala - 60.0).abs() < 1e-6, "Sag 5° H1 peak=1");
        assert!((r1.bhavas[3].bhava_digbala - 60.0).abs() < 1e-6, "Cap 20° H4 peak=4");
        // Continuous Chesta scaling for Saturn at +0.03 deg/day (< 50% of 45)
        assert!(r1.grahas[Graha::Saturn.idx()].chesta_bala < 40.0);

        // Night 2nd third -> Venus=60, Jupiter=60, Moon=0, Mars=0 (never 20.0)
        base.is_day = false;
        base.span_fraction_0_to_1 = Some(0.5);
        // Put Venus in War with Mars (<1°) at equal latitude -> Bimba divisor stays bounded
        base.lons[Graha::Venus.idx()] = 100.3;
        let r2 = compute_shadbala_raw(&base, &ShadbalaConfig::default());
        assert!((r2.grahas[Graha::Venus.idx()].tribhaga_bala - 60.0).abs() < 1e-6);
        assert!(r2.grahas[Graha::Moon.idx()].tribhaga_bala < 1e-6);
        assert!(r2.grahas[Graha::Mars.idx()].tribhaga_bala < 1e-6);
        assert!(r2.grahas[Graha::Mars.idx()].yuddha_delta.abs() < 200.0);
    }
}
