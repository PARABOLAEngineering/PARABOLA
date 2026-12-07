//! Decumbiture (medical crisis) analysis: the illness significators, the Moon's
//! condition at the decumbiture, and the classic crisis days.

use serde::{Deserialize, Serialize};

use crate::analysis::{FullChartAnalysis, compute_planet_kinematics_with_sidereal};
use crate::dasha::jd_to_iso_utc;
use crate::tropical::dignity::{ClassicalPlanet, sign_domicile_lord};
use crate::zodiac::sign_name;
use laminar_one::bindings::{SE_MOON, SE_SUN};
use laminar_one::geom::mod_360;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DecumbitureConfig {
    /// Days after the decumbiture at which crisis is assessed (default 7/14/21/28).
    pub crisis_days: Vec<u32>,
    pub include_minor_aspects: bool,
}

impl Default for DecumbitureConfig {
    fn default() -> Self {
        Self {
            crisis_days: vec![7, 14, 21, 28],
            include_minor_aspects: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CrisisDay {
    pub day: u32,
    pub jd_ut: f64,
    pub utc: String,
    pub moon_phase: String,
    pub moon_sign: String,
    pub note: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DecumbitureReport {
    pub illness_house_lord: String,
    pub ascendant_lord: String,
    /// Lord of the 8th (death) sign — the classical mortality significator.
    pub death_house_lord: String,
    /// Lord of the 12th (confinement / end of the illness) sign.
    pub twelfth_house_lord: String,
    pub moon_sign: String,
    pub moon_phase: String,
    /// "crisis" | "guarded" | "hopeful".
    pub severity: String,
    pub crisis_days: Vec<CrisisDay>,
    pub notes: Vec<String>,
}

fn phase_label(phase: f64) -> &'static str {
    let phase = mod_360(phase);
    if !(45.0..315.0).contains(&phase) {
        "New Moon"
    } else if phase < 135.0 {
        "Waxing"
    } else if phase < 225.0 {
        "Full Moon"
    } else {
        "Waning"
    }
}

fn raw_sign(lon: f64) -> usize {
    ((lon.rem_euclid(360.0)) / 30.0).floor() as usize % 12
}

fn house_sign(analysis: &FullChartAnalysis, house: u8) -> usize {
    let idx = (house as usize).saturating_sub(1);
    if analysis.cusps.len() >= 12 {
        raw_sign(analysis.cusps[idx])
    } else if idx == 0 {
        raw_sign(analysis.asc)
    } else {
        (raw_sign(analysis.asc) + idx) % 12
    }
}

/// True when `aspect` is an applying Ptolemaic aspect between `body` and `other`.
fn applies_to(
    analysis: &FullChartAnalysis,
    body: &str,
    other: &str,
    aspects: &[&str],
    include_minor: bool,
) -> bool {
    let matches = |name: &str| aspects.iter().any(|a| name.eq_ignore_ascii_case(a));
    analysis.aspects.iter().any(|a| {
        let pair = (a.body_a.eq_ignore_ascii_case(body) && a.body_b.eq_ignore_ascii_case(other))
            || (a.body_b.eq_ignore_ascii_case(body) && a.body_a.eq_ignore_ascii_case(other));
        pair && a.is_applying
            && (include_minor || !a.aspect_name.eq_ignore_ascii_case("Quincunx"))
            && matches(&a.aspect_name)
    })
}

fn natal_lunation(analysis: &FullChartAnalysis) -> Result<(f64, f64), String> {
    let sun = analysis
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case("Sun"))
        .ok_or_else(|| "Sun absent from chart".to_string())?;
    let moon = analysis
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case("Moon"))
        .ok_or_else(|| "Moon absent from chart".to_string())?;
    Ok((moon.lon, sun.lon))
}

/// Moon and Sun longitude at an arbitrary instant.
fn lunation_at(jd: f64) -> Option<(f64, f64)> {
    let rows =
        compute_planet_kinematics_with_sidereal(jd, &[SE_SUN as i32, SE_MOON as i32], None, None)
            .ok()?;
    let sun = rows
        .iter()
        .find(|(_, n, _, _)| n.eq_ignore_ascii_case("Sun"))
        .map(|r| r.2)?;
    let moon = rows
        .iter()
        .find(|(_, n, _, _)| n.eq_ignore_ascii_case("Moon"))
        .map(|r| r.2)?;
    Some((moon, sun))
}

pub fn compute_decumbiture(
    analysis: &FullChartAnalysis,
    config: &DecumbitureConfig,
) -> Result<DecumbitureReport, String> {
    if !analysis.jd_ut.is_finite() {
        return Err("Decumbiture Julian Date must be finite".to_string());
    }

    let illness_sign = house_sign(analysis, 6);
    let asc_sign = house_sign(analysis, 1);
    let death_sign = house_sign(analysis, 8);
    let twelfth_sign = house_sign(analysis, 12);
    let illness_house_lord = sign_domicile_lord(illness_sign).name().to_string();
    let ascendant_lord = sign_domicile_lord(asc_sign).name().to_string();
    let death_house_lord = sign_domicile_lord(death_sign).name().to_string();
    let twelfth_house_lord = sign_domicile_lord(twelfth_sign).name().to_string();

    let (moon_lon, sun_lon) = natal_lunation(analysis)?;
    let moon_sign = raw_sign(moon_lon);
    let moon_phase = phase_label(mod_360(moon_lon - sun_lon));
    let moon = analysis
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case("Moon"))
        .ok_or_else(|| "Moon absent from chart".to_string())?;

    let moon_sign_lord = sign_domicile_lord(moon_sign);
    let moon_lord_is_malefic = matches!(
        moon_sign_lord,
        ClassicalPlanet::Mars | ClassicalPlanet::Saturn
    );
    let moon_hard_from_malefic = analysis.aspects.iter().any(|a| {
        let other = if a.body_a.eq_ignore_ascii_case("Moon") {
            &a.body_b
        } else if a.body_b.eq_ignore_ascii_case("Moon") {
            &a.body_a
        } else {
            return false;
        };
        let hard = a.aspect_name.eq_ignore_ascii_case("Square")
            || a.aspect_name.eq_ignore_ascii_case("Opposition");
        a.is_applying && hard && matches!(other.to_ascii_lowercase().as_str(), "mars" | "saturn")
    });

    let severity =
        if matches!(moon.house, 6 | 8 | 12) || (moon_lord_is_malefic && moon_hard_from_malefic) {
            "crisis"
        } else if matches!(moon_sign, 3 | 1 | 11)
            || applies_to(
                analysis,
                "Moon",
                "Venus",
                &["Trine", "Sextile"],
                config.include_minor_aspects,
            )
            || applies_to(
                analysis,
                "Moon",
                "Jupiter",
                &["Trine", "Sextile"],
                config.include_minor_aspects,
            )
        {
            "hopeful"
        } else {
            "guarded"
        };

    let mut crises = Vec::with_capacity(config.crisis_days.len());
    for &day in &config.crisis_days {
        let jd = analysis.jd_ut + day as f64;
        let (moon_at, sun_at) = match lunation_at(jd) {
            Some(v) => v,
            None => {
                crises.push(CrisisDay {
                    day,
                    jd_ut: jd,
                    utc: jd_to_iso_utc(jd),
                    moon_phase: "unknown".to_string(),
                    moon_sign: "unknown".to_string(),
                    note: "Ephemeris unavailable for this instant.".to_string(),
                });
                continue;
            }
        };
        let phase = mod_360(moon_at - sun_at);
        let nearest_quarter = [0.0f64, 90.0, 180.0, 270.0, 360.0]
            .iter()
            .map(|q| (phase - q).abs())
            .fold(360.0f64, f64::min);
        let note = if nearest_quarter <= 10.0 {
            "lunar quarter: a traditional crisis point.".to_string()
        } else {
            format!("{:.0}° from the nearest lunar quarter.", nearest_quarter)
        };
        crises.push(CrisisDay {
            day,
            jd_ut: jd,
            utc: jd_to_iso_utc(jd),
            moon_phase: phase_label(phase).to_string(),
            moon_sign: sign_name(raw_sign(moon_at)).to_string(),
            note,
        });
    }

    let mut notes = vec![
        format!(
            "The 6th-house lord is {illness_house_lord}; the Ascendant lord is {ascendant_lord}."
        ),
        format!(
            "The 8th-house (death) sign is {} ruled by {death_house_lord}; the 12th-house (confinement and the illness's end) sign is {} ruled by {twelfth_house_lord}.",
            sign_name(death_sign),
            sign_name(twelfth_sign)
        ),
        format!(
            "The Moon is in {} at the decumbiture, {}.",
            sign_name(moon_sign),
            moon_phase
        ),
    ];
    match severity {
        "crisis" => notes.push(
            "The Moon is weakened by house placement or malefic contact: the crisis response is emphasised."
                .to_string(),
        ),
        "hopeful" => notes.push(
            "The Moon is in a fertile sign or applying to a benefic: the prognosis is comparatively hopeful."
                .to_string(),
        ),
        _ => notes.push(
            "The Moon's condition is mixed; the crisis days should be watched rather than judged beforehand."
                .to_string(),
        ),
    }
    notes.push(
        "Crisis-day timing follows the traditional septenary (7/14/21/28 days); it is advisory only and never medical advice."
            .to_string(),
    );

    Ok(DecumbitureReport {
        illness_house_lord,
        ascendant_lord,
        death_house_lord,
        twelfth_house_lord,
        moon_sign: sign_name(moon_sign).to_string(),
        moon_phase: moon_phase.to_string(),
        severity: severity.to_string(),
        crisis_days: crises,
        notes,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::analysis::compute_full_chart_analysis_with_sidereal;

    #[test]
    fn decumbiture_reports_crisis_days_and_severity() {
        let chart = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            40.7128,
            -74.0060,
            "P",
            None,
            None,
            &[],
        )
        .unwrap();
        let report = compute_decumbiture(&chart, &DecumbitureConfig::default()).unwrap();
        assert_eq!(report.crisis_days.len(), 4);
        assert!(matches!(
            report.severity.as_str(),
            "crisis" | "guarded" | "hopeful"
        ));
        assert!(!report.illness_house_lord.is_empty());
        assert!(!report.death_house_lord.is_empty());
        assert!(!report.twelfth_house_lord.is_empty());
        assert!(!report.notes.is_empty());
        assert!(report.crisis_days.iter().all(|c| c.jd_ut.is_finite()));
    }
}
