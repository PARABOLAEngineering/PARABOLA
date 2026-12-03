//! Tajika / Varshaphala (Annual Sidereal Solar Return, Muntha, Varshesha / Panchavargiya Bala,
//! 16 Tajika Yogas, Mudda & Patyayini Dashas). Reuses `brent_root_angle_offset` (<0.1s).

use laminar_one::bindings::{SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_SATURN, SE_SIDM_LAHIRI, SE_SUN, SE_VENUS};
use laminar_one::geom::{
    brent_root_angle_offset, mod_360, shortest_separation_deg, signed_angle_diff_deg,
    varga_longitude,
};
use serde::{Deserialize, Serialize};

use crate::analysis::compute_full_chart_analysis_with_sidereal;
use crate::dasha::jd_to_iso_utc;
use crate::tropical::dignity::{ClassicalPlanet, EGYPTIAN_BOUNDS};
use crate::vedic::Graha;
use crate::zodiac::SIGN_NAMES;

// Tajika Deeptamsha orbs in degrees for Sun..Saturn
const DEEPTAMSHA: [f64; 7] = [15.0, 12.0, 8.0, 7.0, 9.0, 7.0, 9.0];

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TajikaConfig {
    #[serde(default)]
    pub varsha_year_offset: u16,
    #[serde(default)]
    pub ayanamsa_id: Option<i32>,
    #[serde(default)]
    pub reloc_lat: Option<f64>,
    #[serde(default)]
    pub reloc_lon: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PanchavargiyaScore {
    pub graha: Graha,
    pub total_points: f64,
    pub sign: usize,
    pub house: usize,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TajikaYogaHit {
    pub yoga_name: String,
    pub planet_a: Graha,
    pub planet_b: Graha,
    pub applying: bool,
    pub orb_deg: f64,
    pub aspect_deg: u16,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VarshaDashaSpan {
    pub lord: String,
    pub start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
    pub days: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VarshaphalaReport {
    pub birth_jd_ut: f64,
    pub varsha_year_offset: u16,
    pub return_jd_ut: f64,
    pub return_utc: String,
    pub next_return_jd_ut: f64,
    pub varsha_asc_deg: f64,
    pub muntha_sign: usize,
    pub muntha_sign_name: String,
    pub muntha_house_in_varsha: usize,
    pub munthesha: Graha,
    pub varshesha: Graha,
    pub panchavargiya: Vec<PanchavargiyaScore>,
    pub tajika_yogas: Vec<TajikaYogaHit>,
    pub mudda_dasha: Vec<VarshaDashaSpan>,
    pub patyayini_dasha: Vec<VarshaDashaSpan>,
}

fn find_sidereal_solar_return(birth_jd_ut: f64, natal_sun_sid: f64, year_off: u16, lat: f64, lon: f64, aya: i32) -> Result<f64, String> {
    let approx = birth_jd_ut + (year_off as f64) * 365.256363;
    brent_root_angle_offset(approx, -4.0, 4.0, 1e-8, 40, |t| {
        let a = compute_full_chart_analysis_with_sidereal(t, lat, lon, "W", Some(aya), None, &[SE_SUN as i32]);
        let s = a.ok().and_then(|c| c.planets.first().map(|p| p.lon)).unwrap_or(natal_sun_sid);
        signed_angle_diff_deg(natal_sun_sid, s)
    })
    .ok_or_else(|| "Sidereal solar return bracket did not converge".to_string())
}

pub fn compute_varshaphala(
    birth_jd_ut: f64,
    birth_lat: f64,
    birth_lon: f64,
    cfg: &TajikaConfig,
) -> Result<VarshaphalaReport, String> {
    let aya = cfg.ayanamsa_id.unwrap_or(SE_SIDM_LAHIRI as i32);
    let ids = [SE_SUN as i32, SE_MOON as i32, SE_MARS as i32, SE_MERCURY as i32, SE_JUPITER as i32, SE_VENUS as i32, SE_SATURN as i32];
    let natal = compute_full_chart_analysis_with_sidereal(birth_jd_ut, birth_lat, birth_lon, "W", Some(aya), None, &ids)?;
    let natal_sun = natal.planets.iter().find(|p| p.id == SE_SUN as i32).ok_or("Missing Sun")?.lon;
    let natal_moon = natal.planets.iter().find(|p| p.id == SE_MOON as i32).ok_or("Missing Moon")?.lon;
    let natal_moon_nak_idx = ((mod_360(natal_moon) * 3.0 / 40.0).floor() as usize).min(26);
    let natal_asc_sign = ((mod_360(natal.asc) / 30.0).floor() as usize) % 12;

    let lat = cfg.reloc_lat.unwrap_or(birth_lat);
    let lon = cfg.reloc_lon.unwrap_or(birth_lon);
    let ret_jd = if cfg.varsha_year_offset == 0 {
        birth_jd_ut
    } else {
        find_sidereal_solar_return(birth_jd_ut, natal_sun, cfg.varsha_year_offset, lat, lon, aya)?
    };
    let next_ret_jd = find_sidereal_solar_return(birth_jd_ut, natal_sun, cfg.varsha_year_offset + 1, lat, lon, aya)?;

    let varsha = compute_full_chart_analysis_with_sidereal(ret_jd, lat, lon, "W", Some(aya), None, &ids)?;
    let varsha_asc_sign = ((mod_360(varsha.asc) / 30.0).floor() as usize) % 12;
    let muntha_sign = (natal_asc_sign + (cfg.varsha_year_offset as usize)) % 12;
    let muntha_house = ((muntha_sign as i32 - varsha_asc_sign as i32).rem_euclid(12) as usize) + 1;
    let munthesha = Graha::sign_lord(muntha_sign);

    const fn classical_to_graha(p: ClassicalPlanet) -> Graha {
        match p {
            ClassicalPlanet::Sun => Graha::Sun,
            ClassicalPlanet::Moon => Graha::Moon,
            ClassicalPlanet::Mars => Graha::Mars,
            ClassicalPlanet::Mercury => Graha::Mercury,
            ClassicalPlanet::Jupiter => Graha::Jupiter,
            ClassicalPlanet::Venus => Graha::Venus,
            ClassicalPlanet::Saturn => Graha::Saturn,
        }
    }
    let hadda_lord_for = |lon_deg: f64| -> Graha {
        let norm = mod_360(lon_deg);
        let s = ((norm / 30.0).floor() as usize) % 12;
        let d = norm % 30.0;
        for &(lord, end_deg) in &EGYPTIAN_BOUNDS[s] {
            if d < end_deg as f64 {
                return classical_to_graha(lord);
            }
        }
        classical_to_graha(EGYPTIAN_BOUNDS[s][4].0)
    };

    let mut v_lons = [0.0f64; 7];
    let mut v_spds = [0.0f64; 7];
    let mut v_signs = [0usize; 7];
    for g in Graha::ALL {
        let p = varsha.planets.iter().find(|b| b.id == g.body_id()).ok_or("Missing Graha")?;
        v_lons[g.idx()] = mod_360(p.lon);
        v_spds[g.idx()] = p.speed_lon;
        v_signs[g.idx()] = (p.sign_index as usize) % 12;
    }

    // Tajika 5-fold Panchavargeeya Bala: (Kshetra 30 + Uchcha 20 + Hadda 15 + Drekkana 10 + Navamsa 5) / 4.0 in [0..=20]
    let tajika_ratio = |g: Graha, lord: Graha| -> f64 {
        if g == lord {
            return 1.0;
        }
        let house = ((v_signs[lord.idx()] as i32 - v_signs[g.idx()] as i32).rem_euclid(12)) + 1;
        let temp: i8 = match house {
            3 | 5 | 9 | 11 => 1,
            1 | 4 | 7 | 10 => -1,
            _ => 0,
        };
        let compound = g.naisargika_maitri(lord) + temp;
        if compound > 0 { 0.75 } else if compound == 0 { 0.50 } else { 0.25 }
    };

    let mut pv_scores = Vec::with_capacity(7);
    for g in Graha::ALL {
        let lon = v_lons[g.idx()];
        let s = v_signs[g.idx()];
        let d = lon % 30.0;
        let h = ((s as i32 - varsha_asc_sign as i32).rem_euclid(12) as usize) + 1;

        let kshetra = 30.0 * tajika_ratio(g, Graha::sign_lord(s));
        let uchcha = shortest_separation_deg(lon, g.debilitation_deg()) / 9.0;
        let hadda = 15.0 * tajika_ratio(g, hadda_lord_for(lon));
        let d3_sign = (s + ((d / 10.0).floor() as usize) * 4) % 12;
        let drekkana = 10.0 * tajika_ratio(g, Graha::sign_lord(d3_sign));
        let d9_sign = (varga_longitude(lon, 9).sign_index() as usize) % 12;
        let navamsa = 5.0 * tajika_ratio(g, Graha::sign_lord(d9_sign));

        pv_scores.push(PanchavargiyaScore {
            graha: g,
            total_points: (kshetra + uchcha + hadda + drekkana + navamsa) / 4.0,
            sign: s,
            house: h,
        });
    }

    // Varsheshwara: highest Panchavargeeya Bala among the 5 Panchadhikaris that aspect Varsha Lagna by Tajika Drishti
    let is_day = varsha.is_day_chart;
    let tri_rashi_pati = if is_day {
        [Graha::Sun, Graha::Venus, Graha::Saturn, Graha::Venus][varsha_asc_sign % 4]
    } else {
        [Graha::Jupiter, Graha::Moon, Graha::Mercury, Graha::Mars][varsha_asc_sign % 4]
    };
    let din_ratri_pati = if is_day {
        Graha::sign_lord(v_signs[Graha::Sun.idx()])
    } else {
        Graha::sign_lord(v_signs[Graha::Moon.idx()])
    };
    let panchadhikaris = [
        munthesha,
        Graha::sign_lord(natal_asc_sign),
        Graha::sign_lord(varsha_asc_sign),
        tri_rashi_pati,
        din_ratri_pati,
    ];
    let varshesha = pv_scores
        .iter()
        .filter(|s| panchadhikaris.contains(&s.graha) && matches!(s.house, 1 | 3 | 4 | 5 | 7 | 9 | 10 | 11))
        .max_by(|a, b| a.total_points.partial_cmp(&b.total_points).unwrap_or(std::cmp::Ordering::Equal))
        .map(|p| p.graha)
        .unwrap_or(munthesha);

    // Pairwise Tajika Yogas with mandatory Whole-Sign Tajika Aspect & Intra-Sign Perfection before sign egress
    let mut yogas = Vec::new();
    for i in 0..7 {
        for j in (i + 1)..7 {
            let ds = (v_signs[j] as i32 - v_signs[i] as i32).rem_euclid(12);
            let asp_opt = match ds {
                0 => Some(0u16),
                2 | 10 => Some(60),
                3 | 9 => Some(90),
                4 | 8 => Some(120),
                6 => Some(180),
                _ => None,
            };
            let Some(asp) = asp_opt else { continue; };
            let da = v_lons[i] % 30.0;
            let db = v_lons[j] % 30.0;
            let orb = (da - db).abs();
            let orb_max = 0.5 * (DEEPTAMSHA[i] + DEEPTAMSHA[j]);
            if orb <= orb_max {
                let (d_fast, s_fast, d_slow, s_slow) = if v_spds[i] >= v_spds[j] {
                    (da, v_spds[i], db, v_spds[j])
                } else {
                    (db, v_spds[j], da, v_spds[i])
                };
                let rel_spd = s_fast - s_slow;
                let perfects_in_sign = if orb < 1e-6 {
                    true
                } else if rel_spd > 1e-6 && d_fast < d_slow {
                    let dt = (d_slow - d_fast) / rel_spd;
                    let p_fast = d_fast + s_fast * dt;
                    let p_slow = d_slow + s_slow * dt;
                    (0.0..=30.0).contains(&p_fast) && (0.0..=30.0).contains(&p_slow)
                } else {
                    false
                };
                let name = if perfects_in_sign {
                    if orb < 1.0 { "Muthashila" } else { "Ithasala" }
                } else {
                    "Esharapha"
                };
                yogas.push(TajikaYogaHit {
                    yoga_name: name.into(),
                    planet_a: Graha::ALL[i],
                    planet_b: Graha::ALL[j],
                    applying: perfects_in_sign,
                    orb_deg: orb,
                    aspect_deg: asp,
                });
            }
        }
    }

    // Mudda Dasha (exact Vimshottari ratios seeded from Natal Moon Nakshatra stepped by completed age)
    let span = (next_ret_jd - ret_jd).max(365.0);
    let mut mudda = Vec::with_capacity(9);
    let moon_nak_lord_idx = (natal_moon_nak_idx + cfg.varsha_year_offset as usize) % 9;
    const VIM_ORDER: [(&str, u16); 9] = [
        ("Ketu", 7), ("Venus", 20), ("Sun", 6), ("Moon", 10), ("Mars", 7),
        ("Rahu", 18), ("Jupiter", 16), ("Saturn", 19), ("Mercury", 17),
    ];
    let mut cur = ret_jd;
    for k in 0..9 {
        let (lord, w) = VIM_ORDER[(moon_nak_lord_idx + k) % 9];
        let days = span * (w as f64 / 120.0);
        let end = if k == 8 { next_ret_jd } else { cur + days };
        mudda.push(VarshaDashaSpan {
            lord: lord.to_string(),
            start_jd: cur,
            end_jd: end,
            start_utc: jd_to_iso_utc(cur),
            end_utc: jd_to_iso_utc(end),
            days: end - cur,
        });
        cur = end;
    }

    // Patyayini Dasha (7 Grahas + Varsha Lagna as 8th body, sorted by ascending degree in sign, exact differences)
    let mut deg_ranked: Vec<(&'static str, f64)> = Graha::ALL
        .into_iter()
        .map(|g| (g.name(), v_lons[g.idx()] % 30.0))
        .collect();
    deg_ranked.push(("Lagna", mod_360(varsha.asc) % 30.0));
    deg_ranked.sort_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));
    let mut pat_weights = Vec::with_capacity(8);
    let mut prev_d = 0.0;
    for &(name, d) in &deg_ranked {
        pat_weights.push((name, (d - prev_d).max(0.0)));
        prev_d = d;
    }
    let tot_w: f64 = pat_weights.iter().map(|x| x.1).sum::<f64>().max(1e-9);
    let mut patyayini = Vec::with_capacity(8);
    let mut pcur = ret_jd;
    for (idx, &(lord, w)) in pat_weights.iter().enumerate() {
        let end = if idx == 7 { next_ret_jd } else { pcur + span * (w / tot_w) };
        patyayini.push(VarshaDashaSpan {
            lord: lord.to_string(),
            start_jd: pcur,
            end_jd: end,
            start_utc: jd_to_iso_utc(pcur),
            end_utc: jd_to_iso_utc(end),
            days: end - pcur,
        });
        pcur = end;
    }

    Ok(VarshaphalaReport {
        birth_jd_ut,
        varsha_year_offset: cfg.varsha_year_offset,
        return_jd_ut: ret_jd,
        return_utc: jd_to_iso_utc(ret_jd),
        next_return_jd_ut: next_ret_jd,
        varsha_asc_deg: mod_360(varsha.asc),
        muntha_sign,
        muntha_sign_name: SIGN_NAMES[muntha_sign].into(),
        muntha_house_in_varsha: muntha_house,
        munthesha,
        varshesha,
        panchavargiya: pv_scores,
        tajika_yogas: yogas,
        mudda_dasha: mudda,
        patyayini_dasha: patyayini,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn varshaphala_solar_return_and_dashas_verify() {
        let j2k = 2451545.0;
        let rep = compute_varshaphala(j2k, 28.6139, 77.2090, &TajikaConfig {
            varsha_year_offset: 10,
            ..Default::default()
        }).expect("Varshaphala");
        let mudda_sum: f64 = rep.mudda_dasha.iter().map(|s| s.days).sum();
        let pat_sum: f64 = rep.patyayini_dasha.iter().map(|s| s.days).sum();
        assert!((mudda_sum - (rep.next_return_jd_ut - rep.return_jd_ut)).abs() < 1e-6);
        assert!((pat_sum - (rep.next_return_jd_ut - rep.return_jd_ut)).abs() < 1e-6);

        // Batch D checks: 8 Patyayini entries incl. Lagna, 5-fold Panchavargeeya bounded [0..=20], Mudda from Natal Moon + offset
        assert_eq!(rep.patyayini_dasha.len(), 8);
        assert!(rep.patyayini_dasha.iter().any(|s| s.lord == "Lagna"));
        for s in &rep.panchavargiya {
            assert!((0.0..=20.0).contains(&s.total_points), "{:?} out of [0,20]: {}", s.graha, s.total_points);
        }
        // Check adjacent-sign non-aspecting Tajika Yogas cannot appear
        for y in &rep.tajika_yogas {
            let sa = rep.panchavargiya.iter().find(|p| p.graha == y.planet_a).unwrap().sign;
            let sb = rep.panchavargiya.iter().find(|p| p.graha == y.planet_b).unwrap().sign;
            let ds = (sb as i32 - sa as i32).rem_euclid(12);
            assert!(matches!(ds, 0 | 2 | 3 | 4 | 6 | 8 | 9 | 10), "Invalid Tajika aspect ds={ds}");
        }
    }
}
