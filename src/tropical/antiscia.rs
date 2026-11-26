//! Tropical Antiscia & Contra-Antiscia Engine (`CIRCLE_TICKS` exact involutions,
//! Bodily Antiscion via sin δ / sin ε with OOB check, Classical/Modern Orbs, Applying kinematics).

use laminar_one::geom::{
    CircleTicks, CIRCLE_TICKS, antiscia_deg, contra_antiscia_deg, mod_360, shortest_separation_deg,
};
use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AntisciaOrbProfile {
    #[default]
    ClassicalTight, // 1.5°
    ModernBroad,    // 2.5°
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AntisciaPointInfo {
    pub body_name: String,
    pub lon_deg: f64,
    pub antiscion_deg: f64,
    pub antiscion_sign: String,
    pub contra_antiscion_deg: f64,
    pub contra_antiscion_sign: String,
    pub bodily_antiscion_deg: Option<f64>,
    pub bodily_oob: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AntisciaContact {
    pub body_a: String,
    pub body_b: String,
    pub kind: String, // "Antiscion" | "Contra-Antiscion"
    pub orb_deg: f64,
    pub is_applying: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AntisciaReport {
    pub jd_ut: f64,
    pub true_obliquity_deg: f64,
    pub max_orb_deg: f64,
    pub frame_note: String,
    pub points: Vec<AntisciaPointInfo>,
    pub contacts: Vec<AntisciaContact>,
}

const HALF_CIRCLE: u64 = CIRCLE_TICKS / 2;
const THREE_HALF_CIRCLE: u64 = HALF_CIRCLE * 3;

#[inline]
pub fn antiscia_ticks(t: CircleTicks) -> CircleTicks {
    let v = t.0 % CIRCLE_TICKS;
    CircleTicks(if v <= HALF_CIRCLE {
        HALF_CIRCLE - v
    } else {
        THREE_HALF_CIRCLE - v
    })
}

#[inline]
pub fn contra_antiscia_ticks(t: CircleTicks) -> CircleTicks {
    let v = t.0 % CIRCLE_TICKS;
    CircleTicks(if v == 0 { 0 } else { CIRCLE_TICKS - v })
}

/// Computes exact bodily antiscion via declination `sin δ / sin ε`, returning `None` if OOB (`|δ| > ε`).
pub fn bodily_antiscion_deg(lon_deg: f64, dec_deg: f64, true_obliquity_deg: f64) -> Option<f64> {
    let ratio = dec_deg.to_radians().sin() / true_obliquity_deg.to_radians().sin();
    if ratio.abs() > 1.0 {
        return None; // Out of Bounds (no ecliptic point has equal declination!)
    }
    let lambda_eq = ratio.asin().to_degrees();
    let norm = mod_360(lon_deg);
    let cand1 = mod_360(180.0 - lambda_eq);
    let cand2 = mod_360(lambda_eq);
    let reflected = if shortest_separation_deg(cand1, antiscia_deg(norm)) <= shortest_separation_deg(cand2, antiscia_deg(norm)) {
        cand1
    } else {
        cand2
    };
    Some(reflected)
}

pub fn compute_antiscia_report(
    analysis: &FullChartAnalysis,
    profile: AntisciaOrbProfile,
    custom_orb: Option<f64>,
) -> AntisciaReport {
    let max_orb = custom_orb.unwrap_or(match profile {
        AntisciaOrbProfile::ClassicalTight => 1.5,
        AntisciaOrbProfile::ModernBroad => 2.5,
    });
    let is_sid = analysis.zodiac_mode.to_ascii_lowercase().contains("sidereal");
    let frame_note = if is_sid {
        "Antiscia reflect across tropical solstices/equinoxes (0° Cancer/Capricorn); sidereal coordinates mirror sidereal Karkata/Makara".into()
    } else {
        "Solstitial reflection across 0° Cancer / 0° Capricorn (sin(180-λ) = sin λ)".into()
    };

    let mut entries: Vec<(String, f64, f64, f64)> = analysis
        .planets
        .iter()
        .map(|p| (p.name.clone(), mod_360(p.lon), p.speed_lon, p.dec))
        .collect();
    if analysis.asc.is_finite() {
        let sin_eps = analysis.true_obliquity_deg.to_radians().sin();
        let ecl_dec = |lon_active: f64| -> f64 {
            let trop_lon = mod_360(lon_active + analysis.ayanamsa_deg);
            (sin_eps * trop_lon.to_radians().sin())
                .clamp(-1.0, 1.0)
                .asin()
                .to_degrees()
        };
        entries.push(("Ascendant".into(), mod_360(analysis.asc), 0.0, ecl_dec(analysis.asc)));
        entries.push(("MC".into(), mod_360(analysis.mc), 0.0, ecl_dec(analysis.mc)));
    }

    let points: Vec<AntisciaPointInfo> = entries
        .iter()
        .map(|(nm, lon, _, dec)| {
            let a = antiscia_deg(*lon);
            let ca = contra_antiscia_deg(*lon);
            let sa = ((a / 30.0).floor() as usize) % 12;
            let sca = ((ca / 30.0).floor() as usize) % 12;
            let trop_lon = mod_360(*lon + analysis.ayanamsa_deg);
            let bod = bodily_antiscion_deg(trop_lon, *dec, analysis.true_obliquity_deg)
                .map(|b| mod_360(b - analysis.ayanamsa_deg));
            AntisciaPointInfo {
                body_name: nm.clone(),
                lon_deg: *lon,
                antiscion_deg: a,
                antiscion_sign: SIGN_NAMES[sa].into(),
                contra_antiscion_deg: ca,
                contra_antiscion_sign: SIGN_NAMES[sca].into(),
                bodily_antiscion_deg: bod,
                bodily_oob: bod.is_none(),
            }
        })
        .collect();

    let mut contacts = Vec::new();
    for i in 0..entries.len() {
        for j in (i + 1)..entries.len() {
            let (na, la, va, _) = &entries[i];
            let (nb, lb, vb, _) = &entries[j];
            let orb_ant = shortest_separation_deg(antiscia_deg(*la), *lb);
            let orb_ca = shortest_separation_deg(contra_antiscia_deg(*la), *lb);
            let dt = 0.01;
            let movable = va.abs() > 1e-9 || vb.abs() > 1e-9;
            if orb_ant <= max_orb {
                let is_applying = if orb_ant <= 1e-6 || !movable {
                    false
                } else {
                    let next_orb = shortest_separation_deg(antiscia_deg(la + va * dt), lb + vb * dt);
                    next_orb < orb_ant
                };
                contacts.push(AntisciaContact {
                    body_a: na.clone(),
                    body_b: nb.clone(),
                    kind: "Antiscion".into(),
                    orb_deg: orb_ant,
                    is_applying,
                });
            }
            if orb_ca <= max_orb {
                let is_applying = if orb_ca <= 1e-6 || !movable {
                    false
                } else {
                    let next_orb = shortest_separation_deg(contra_antiscia_deg(la + va * dt), lb + vb * dt);
                    next_orb < orb_ca
                };
                contacts.push(AntisciaContact {
                    body_a: na.clone(),
                    body_b: nb.clone(),
                    kind: "Contra-Antiscion".into(),
                    orb_deg: orb_ca,
                    is_applying,
                });
            }
        }
    }
    contacts.sort_by(|a, b| a.orb_deg.partial_cmp(&b.orb_deg).unwrap_or(std::cmp::Ordering::Equal));

    AntisciaReport {
        jd_ut: analysis.jd_ut,
        true_obliquity_deg: analysis.true_obliquity_deg,
        max_orb_deg: max_orb,
        frame_note,
        points,
        contacts,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn t1_to_t10_antiscia_golden_vectors_verify() {
        let cases = [
            (0.0, 180.0, 0.0),
            (90.0, 90.0, 270.0),
            (180.0, 0.0, 180.0),
            (270.0, 270.0, 90.0),
            (359.9999, 180.0001, 0.0001),
            (75.5, 104.5, 284.5),
            (222.25, 317.75, 137.75),
            (342.5, 197.5, 17.5),
        ];
        for (inp, exp_a, exp_ca) in cases {
            assert!(shortest_separation_deg(antiscia_deg(inp), exp_a) < 1e-11);
            assert!(shortest_separation_deg(contra_antiscia_deg(inp), exp_ca) < 1e-11);
            let t = CircleTicks::from_deg(inp);
            assert_eq!(antiscia_ticks(antiscia_ticks(t)), t);
            assert_eq!(contra_antiscia_ticks(contra_antiscia_ticks(t)), t);
        }
        // T9: 179.5° vs 359.5° -> orb = 1.0°
        assert!((shortest_separation_deg(antiscia_deg(179.5), 359.5) - 1.0).abs() < 1e-12);
        // T10 (β != 0): Sun (0°, δ=0°) vs Moon (180°, β=+5° -> δ≈+4.585°) -> Antiscion exact 0.0° while dec Δ != 0
        assert!(shortest_separation_deg(antiscia_deg(0.0), 180.0) < 1e-12);
        assert!(bodily_antiscion_deg(90.0, 25.0, 23.4393).is_none()); // OOB guard
    }

    #[test]
    fn batch_c_antiscia_asc_mc_use_true_declination_not_zero() {
        let mut chart = crate::analysis::compute_full_chart_analysis(
            2451545.25, 40.7128, -74.0060, "W", None, &[],
        )
        .unwrap();
        chart.asc = 105.0; // 15° Cancer -> true ecliptic dec ≈ +22.6°, bodily antiscion ≈ 75° (15° Gemini)
        chart.mc = 15.0;
        let rep = compute_antiscia_report(&chart, AntisciaOrbProfile::ClassicalTight, None);
        let asc_pt = rep.points.iter().find(|p| p.body_name == "Ascendant").unwrap();
        let bod = asc_pt.bodily_antiscion_deg.expect("ASC at 15° Cancer is inside obliquity");
        assert!(
            shortest_separation_deg(bod, 75.0) < 0.05,
            "ASC 15° Cancer bodily antiscion should be ~75°, got {bod}"
        );
    }
}
