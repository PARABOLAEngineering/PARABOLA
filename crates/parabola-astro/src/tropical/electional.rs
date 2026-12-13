//! Electional search: scan a date range, score each moment's chart for fitness
//! for a task category, and return ranked candidates. Optional horary judgment
//! adds a perfection/denial veto. Results always carry a disclaimer: these are
//! traditional heuristics, not deterministic predictions or professional advice.

use chrono::Datelike;
use serde::{Deserialize, Serialize};

use crate::analysis::{
    AnalyzedPlanet, FullChartAnalysis, compute_full_chart_analysis_with_sidereal,
};
use crate::chart_model::jd_to_utc;
use crate::dasha::jd_to_iso_utc;
use crate::lunations::is_moon_void_of_course;
use crate::tropical::dignity::sign_domicile_lord;
use crate::tropical::horary::{HoraryConfig, judge_horary};
use crate::tropical::planetary_hours::{
    PLANETARY_DAY_RULERS, PlanetaryHoursReport, compute_planetary_hours, planetary_hour_at,
    ruler_for_planetary_hour,
};
use crate::zodiac::sign_name;
use laminar_one::geom::{mod_360, signed_angle_diff_deg};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum ElectionCategory {
    Marriage,
    Business,
    Travel,
    Surgery,
    Legal,
    RealEstate,
    HomePurchase,
    Childbirth,
    #[default]
    General,
}

impl ElectionCategory {
    pub const ALL: [Self; 9] = [
        Self::Marriage,
        Self::Business,
        Self::Travel,
        Self::Surgery,
        Self::Legal,
        Self::RealEstate,
        Self::HomePurchase,
        Self::Childbirth,
        Self::General,
    ];

    pub const fn label(self) -> &'static str {
        match self {
            Self::Marriage => "marriage",
            Self::Business => "business",
            Self::Travel => "travel",
            Self::Surgery => "surgery",
            Self::Legal => "legal",
            Self::RealEstate => "real_estate",
            Self::HomePurchase => "home_purchase",
            Self::Childbirth => "childbirth",
            Self::General => "general",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ElectionConfig {
    pub category: ElectionCategory,
    pub start_jd_ut: f64,
    pub end_jd_ut: f64,
    pub lat: f64,
    pub lon: f64,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    /// Scan granularity in minutes (default 60).
    #[serde(default = "default_step_minutes")]
    pub step_minutes: u32,
    #[serde(default = "default_max_results")]
    pub max_results: usize,
    /// Drop candidates below this 0..100 score (default 55).
    #[serde(default = "default_min_score")]
    pub min_score: f64,
    /// Veto Moon void-of-course moments (default true).
    #[serde(default = "default_true")]
    pub veto_void_of_course: bool,
    /// Run the horary judgment on each candidate as an additional filter.
    #[serde(default)]
    pub include_horary_judgment: bool,
    /// Quesited house used when `include_horary_judgment` is on (default 7).
    #[serde(default = "default_seventh")]
    pub horary_quesited_house: u8,
}

fn default_hsys() -> String {
    "P".to_string()
}
fn default_step_minutes() -> u32 {
    60
}
fn default_max_results() -> usize {
    10
}
fn default_min_score() -> f64 {
    55.0
}
fn default_true() -> bool {
    true
}
fn default_seventh() -> u8 {
    7
}

impl Default for ElectionConfig {
    fn default() -> Self {
        Self {
            category: ElectionCategory::General,
            start_jd_ut: 0.0,
            end_jd_ut: 0.0,
            lat: 0.0,
            lon: 0.0,
            hsys: default_hsys(),
            step_minutes: default_step_minutes(),
            max_results: default_max_results(),
            min_score: default_min_score(),
            veto_void_of_course: default_true(),
            include_horary_judgment: false,
            horary_quesited_house: default_seventh(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ElectionScoreComponent {
    pub name: String,
    pub points: f64,
    pub detail: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ElectionCandidate {
    pub jd_ut: f64,
    pub utc: String,
    /// 0..100 fitness score.
    pub score: f64,
    /// "excellent" | "good" | "fair" | "poor".
    pub grade: String,
    pub planetary_day_ruler: String,
    pub planetary_hour_ruler: String,
    pub moon_sign: String,
    pub moon_phase: String,
    pub ascendant_lord: String,
    pub components: Vec<ElectionScoreComponent>,
    pub warnings: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub horary_verdict: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ElectionSearchReport {
    pub category: ElectionCategory,
    pub disclaimer: String,
    pub scanned_charts: u32,
    pub candidates: Vec<ElectionCandidate>,
    pub notes: Vec<String>,
}

pub const ELECTION_DISCLAIMER: &str = "Electional ratings are traditional heuristic guidance derived from planetary hours, Moon condition, and essential dignity. They are presented as options, not deterministic predictions, and are not professional medical, legal, or financial advice. Verify any real-world decision independently.";

fn significators(category: ElectionCategory) -> (&'static str, &'static str) {
    match category {
        ElectionCategory::Marriage => ("Venus", "Moon"),
        ElectionCategory::Business | ElectionCategory::Legal => ("Mercury", "Jupiter"),
        ElectionCategory::Travel => ("Moon", "Mercury"),
        // For surgery the Moon is the primary, and Saturn (restriction) is
        // watched as a hazard rather than courted.
        ElectionCategory::Surgery => ("Moon", "Saturn"),
        ElectionCategory::RealEstate
        | ElectionCategory::HomePurchase
        | ElectionCategory::Childbirth => ("Moon", "Venus"),
        ElectionCategory::General => ("Sun", "Moon"),
    }
}

fn find_planet<'a>(chart: &'a FullChartAnalysis, name: &str) -> Option<&'a AnalyzedPlanet> {
    chart
        .planets
        .iter()
        .find(|p| p.name.eq_ignore_ascii_case(name))
}

fn raw_sign(lon: f64) -> usize {
    ((lon.rem_euclid(360.0)) / 30.0).floor() as usize % 12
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

fn is_strong(planet: &AnalyzedPlanet) -> bool {
    planet
        .dignity
        .as_deref()
        .is_some_and(|d| !d.eq_ignore_ascii_case("peregrine"))
}

fn is_combust(chart: &FullChartAnalysis, planet: &AnalyzedPlanet) -> bool {
    if planet.name.eq_ignore_ascii_case("Sun") {
        return false;
    }
    find_planet(chart, "Sun")
        .is_some_and(|sun| signed_angle_diff_deg(planet.lon, sun.lon).abs() < 8.5)
}

/// True when an applying aspect of one of `kinds` exists between `a` and `b`.
fn applies_to(chart: &FullChartAnalysis, a: &str, b: &str, kinds: &[&str]) -> bool {
    chart.aspects.iter().any(|x| {
        let pair = (x.body_a.eq_ignore_ascii_case(a) && x.body_b.eq_ignore_ascii_case(b))
            || (x.body_b.eq_ignore_ascii_case(a) && x.body_a.eq_ignore_ascii_case(b));
        pair && x.is_applying && kinds.iter().any(|k| x.aspect_name.eq_ignore_ascii_case(k))
    })
}

fn fallback_day_ruler(jd: f64, lon: f64) -> String {
    let local = jd_to_utc(jd + lon / 360.0);
    PLANETARY_DAY_RULERS[local.weekday().num_days_from_sunday() as usize].to_string()
}

fn grade_for(score: f64) -> &'static str {
    if score >= 85.0 {
        "excellent"
    } else if score >= 70.0 {
        "good"
    } else if score >= 55.0 {
        "fair"
    } else {
        "poor"
    }
}

fn add_component(
    components: &mut Vec<ElectionScoreComponent>,
    name: &str,
    points: f64,
    detail: impl Into<String>,
) {
    components.push(ElectionScoreComponent {
        name: name.to_string(),
        points,
        detail: detail.into(),
    });
}

/// Search electional windows. Implemented in `electional.rs`.
pub fn search_elections(config: &ElectionConfig) -> Result<ElectionSearchReport, String> {
    if !config.start_jd_ut.is_finite() || !config.end_jd_ut.is_finite() {
        return Err("Election range Julian Dates must be finite".to_string());
    }
    if config.end_jd_ut <= config.start_jd_ut {
        return Err("Election end Julian Date must be after the start".to_string());
    }
    if !config.lat.is_finite() || !config.lon.is_finite() {
        return Err("Election latitude and longitude must be finite".to_string());
    }
    if config.lat.abs() > 90.0 || config.lon.abs() > 360.0 {
        return Err("Election latitude must be within ±90° and longitude within ±360°".to_string());
    }
    if config.step_minutes < 1 {
        return Err("Election step must be at least one minute".to_string());
    }

    let step_jd = config.step_minutes as f64 / (24.0 * 60.0);
    let moments = ((config.end_jd_ut - config.start_jd_ut) / step_jd).floor() as usize + 1;
    if moments > 50_000 {
        return Err(format!(
            "Election scan would evaluate {moments} moments (limit 50,000). Narrow the range or widen the step."
        ));
    }

    let (primary, secondary) = significators(config.category);
    let mut candidates: Vec<ElectionCandidate> = Vec::new();
    let mut scanned: u32 = 0;
    let mut hours_cache: Option<(f64, f64, PlanetaryHoursReport)> = None;

    for n in 0..moments {
        let jd = config.start_jd_ut + n as f64 * step_jd;
        if jd > config.end_jd_ut + 1e-9 {
            break;
        }
        let chart = match compute_full_chart_analysis_with_sidereal(
            jd,
            config.lat,
            config.lon,
            &config.hsys,
            None,
            None,
            &[],
        ) {
            Ok(c) => c,
            Err(_) => continue,
        };
        scanned += 1;

        let moon = match find_planet(&chart, "Moon") {
            Some(m) => m,
            None => continue,
        };
        let sun = match find_planet(&chart, "Sun") {
            Some(s) => s,
            None => continue,
        };
        let phase = mod_360(moon.lon - sun.lon);
        let moon_voc = is_moon_void_of_course(jd);
        if config.veto_void_of_course && moon_voc {
            continue;
        }

        // Planetary day/hour rulers, cached across the sunrise-to-sunrise span.
        let report = match &hours_cache {
            Some((start, end, r)) if jd >= *start && jd < *end => r.clone(),
            _ => {
                let r = match compute_planetary_hours(jd, config.lat, config.lon) {
                    Ok(r) => r,
                    Err(e) => {
                        return Err(format!("Planetary hours unavailable at JD {jd:.5}: {e}"));
                    }
                };
                let span = match (r.sunrise_jd_ut, r.next_sunrise_jd_ut) {
                    (Some(s), Some(e)) => (s, e),
                    _ => (jd - 1.0, jd + 2.0),
                };
                hours_cache = Some((span.0, span.1, r.clone()));
                r
            }
        };
        let day_ruler = report
            .day_ruler
            .clone()
            .unwrap_or_else(|| fallback_day_ruler(jd, config.lon));
        let clock_hour = (((jd + 0.5 + config.lon / 360.0).rem_euclid(1.0)) * 24.0).floor() as u32;
        let hour_ruler = planetary_hour_at(&report, jd)
            .map(|h| h.ruler.clone())
            .unwrap_or_else(|| ruler_for_planetary_hour(&day_ruler, clock_hour.min(23)));

        let asc_lon = chart.cusps.first().copied().unwrap_or(chart.asc);
        let ascendant_lord = sign_domicile_lord(raw_sign(asc_lon)).name().to_string();
        let asc_lord_planet = find_planet(&chart, &ascendant_lord);

        let mut components = Vec::with_capacity(6);
        let mut warnings = Vec::new();
        let mut score = 0.0f64;

        // 1. Moon condition (nominal 25).
        let mut moon_pts = 0.0f64;
        let waxing = phase > 0.0 && phase < 180.0;
        if waxing {
            moon_pts += 8.0;
        }
        let fertile = matches!(moon.sign_index, 1 | 3 | 11);
        if fertile {
            moon_pts += 6.0;
        }
        let moon_benefic = applies_to(&chart, "Moon", "Venus", &["Trine", "Sextile"])
            || applies_to(&chart, "Moon", "Jupiter", &["Trine", "Sextile"]);
        if moon_benefic {
            moon_pts += 6.0;
        }
        let moon_malefic = applies_to(&chart, "Moon", "Mars", &["Square", "Opposition"])
            || applies_to(&chart, "Moon", "Saturn", &["Square", "Opposition"]);
        if moon_malefic {
            moon_pts -= 10.0;
        }
        if moon_voc {
            moon_pts -= 12.0;
        }
        add_component(
            &mut components,
            "Moon condition",
            moon_pts,
            format!(
                "{}{}{}{}{}",
                if waxing { "waxing; " } else { "waning; " },
                if fertile { "fertile sign; " } else { "" },
                if moon_benefic {
                    "benefic support; "
                } else {
                    ""
                },
                if moon_malefic {
                    "malefic affliction; "
                } else {
                    ""
                },
                if moon_voc {
                    "void of course"
                } else {
                    "in course"
                }
            ),
        );
        score += moon_pts;

        // 2. Day/hour ruler (nominal 20).
        let mut ruler_pts = 0.0f64;
        if day_ruler.eq_ignore_ascii_case(primary) || hour_ruler.eq_ignore_ascii_case(primary) {
            ruler_pts += 10.0;
        } else if day_ruler.eq_ignore_ascii_case(secondary)
            || hour_ruler.eq_ignore_ascii_case(secondary)
        {
            ruler_pts += 5.0;
        }
        add_component(
            &mut components,
            "Day/hour ruler",
            ruler_pts,
            format!("day {day_ruler}, hour {hour_ruler}; primary {primary}, secondary {secondary}"),
        );
        score += ruler_pts;

        // 3. Ascendant lord (nominal 15).
        let mut asc_pts = 0.0f64;
        if let Some(p) = asc_lord_planet {
            if is_strong(p) {
                asc_pts += 8.0;
            }
            if p.is_retrograde {
                asc_pts -= 5.0;
            } else {
                asc_pts += 5.0;
            }
        }
        add_component(
            &mut components,
            "Ascendant lord",
            asc_pts,
            format!(
                "{} {}",
                ascendant_lord,
                asc_lord_planet
                    .map(|p| if p.is_retrograde {
                        "retrograde"
                    } else {
                        "direct"
                    })
                    .unwrap_or("absent")
            ),
        );
        score += asc_pts;

        // 4. Category significators (nominal 20).
        let mut sig_pts = 0.0f64;
        for (name, strong_bonus, weak_bonus) in
            [(primary, 12.0f64, 6.0f64), (secondary, 8.0f64, 4.0f64)]
        {
            if let Some(p) = find_planet(&chart, name) {
                let retro = p.is_retrograde;
                let combust = is_combust(&chart, p);
                if retro || combust {
                    sig_pts -= 4.0;
                } else if is_strong(p) {
                    sig_pts += strong_bonus;
                } else {
                    sig_pts += weak_bonus;
                }
                if name.eq_ignore_ascii_case(primary) {
                    if retro {
                        warnings.push(format!("Primary significator {primary} is retrograde."));
                    }
                    if combust {
                        warnings.push(format!("Primary significator {primary} is combust."));
                    }
                }
            }
        }
        add_component(
            &mut components,
            "Category significator",
            sig_pts,
            format!("primary {primary}, secondary {secondary}"),
        );
        score += sig_pts;

        // 5. Malefic affliction (starts at 10).
        let mut mal_pts = 10.0f64;
        let malefic_penalty = if config.category == ElectionCategory::Surgery {
            8.0
        } else {
            5.0
        };
        for target in ["Moon", ascendant_lord.as_str(), primary] {
            if applies_to(&chart, "Mars", target, &["Square", "Opposition"])
                || applies_to(&chart, "Saturn", target, &["Square", "Opposition"])
            {
                mal_pts -= malefic_penalty;
            }
        }
        mal_pts = mal_pts.max(0.0);
        add_component(
            &mut components,
            "Malefic affliction",
            mal_pts,
            "Mars/Saturn contacts to Moon, Ascendant lord, or significator",
        );
        score += mal_pts;

        // 6. Benefic support (nominal 10).
        let mut ben_pts = 0.0f64;
        for target in ["Moon", ascendant_lord.as_str(), primary] {
            if applies_to(&chart, "Venus", target, &["Trine", "Sextile"])
                || applies_to(&chart, "Jupiter", target, &["Trine", "Sextile"])
            {
                ben_pts += 5.0;
            }
        }
        ben_pts = ben_pts.min(10.0);
        add_component(
            &mut components,
            "Benefic support",
            ben_pts,
            "Venus/Jupiter trines and sextiles to Moon, Ascendant lord, or significator",
        );
        score += ben_pts;

        let mut horary_verdict = None;
        if config.include_horary_judgment {
            match judge_horary(
                &chart,
                &HoraryConfig {
                    quesited_house: config.horary_quesited_house,
                    ..Default::default()
                },
            ) {
                Ok(judgment) => {
                    match judgment.verdict.as_str() {
                        "perfects" | "translation" => score += 8.0,
                        "refranation" | "prohibition" | "no perfection" => score -= 15.0,
                        _ => {}
                    }
                    horary_verdict = Some(judgment.verdict);
                }
                Err(e) => warnings.push(format!("Horary judgment unavailable: {e}")),
            }
        }

        score = score.clamp(0.0, 100.0);
        let score = (score * 10.0).round() / 10.0;

        if score < config.min_score {
            continue;
        }

        candidates.push(ElectionCandidate {
            jd_ut: jd,
            utc: jd_to_iso_utc(jd),
            score,
            grade: grade_for(score).to_string(),
            planetary_day_ruler: day_ruler,
            planetary_hour_ruler: hour_ruler,
            moon_sign: sign_name(raw_sign(moon.lon)).to_string(),
            moon_phase: phase_label(phase).to_string(),
            ascendant_lord,
            components,
            warnings,
            horary_verdict,
        });
    }

    candidates.sort_by(|a, b| {
        b.score
            .partial_cmp(&a.score)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| {
                a.jd_ut
                    .partial_cmp(&b.jd_ut)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
    });
    candidates.truncate(config.max_results);

    let mut notes = vec![
        "Traditional heuristic scoring; see the disclaimer before acting on any result."
            .to_string(),
        format!(
            "Category {} uses {} as primary and {} as secondary significator.",
            config.category.label(),
            primary,
            secondary
        ),
    ];
    if candidates.is_empty() {
        notes.push(format!(
            "No moment scored at least {:.0}/100 in this window. Widen the range, lower the threshold, or relax the void-of-course veto.",
            config.min_score
        ));
    }

    Ok(ElectionSearchReport {
        category: config.category,
        disclaimer: ELECTION_DISCLAIMER.to_string(),
        scanned_charts: scanned,
        candidates,
        notes,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn base_config(category: ElectionCategory) -> ElectionConfig {
        ElectionConfig {
            category,
            start_jd_ut: 2451544.5,
            end_jd_ut: 2451544.5 + 30.0,
            lat: 40.7128,
            lon: -74.0060,
            hsys: "P".to_string(),
            step_minutes: 240,
            max_results: 5,
            min_score: 0.0,
            veto_void_of_course: false,
            include_horary_judgment: false,
            horary_quesited_house: 7,
        }
    }

    #[test]
    fn marriage_search_returns_ranked_candidates() {
        let config = base_config(ElectionCategory::Marriage);
        let report = search_elections(&config).unwrap();
        assert_eq!(report.disclaimer, ELECTION_DISCLAIMER);
        assert!(report.scanned_charts > 0);
        assert!(report.candidates.len() <= config.max_results as usize);
        assert!(
            report
                .candidates
                .iter()
                .all(|c| (0.0..=100.0).contains(&c.score))
        );
        assert!(
            report
                .candidates
                .windows(2)
                .all(|w| w[0].score >= w[1].score)
        );
        assert_eq!(report.candidates[0].components.len(), 6);
    }

    #[test]
    fn rejects_empty_or_inverted_range() {
        let mut config = base_config(ElectionCategory::General);
        config.end_jd_ut = config.start_jd_ut;
        assert!(search_elections(&config).is_err());
        config.end_jd_ut = config.start_jd_ut - 1.0;
        assert!(search_elections(&config).is_err());
    }

    #[test]
    fn rejects_oversized_scan() {
        let mut config = base_config(ElectionCategory::General);
        config.end_jd_ut = config.start_jd_ut + 5000.0;
        config.step_minutes = 1;
        assert!(search_elections(&config).is_err());
    }

    #[test]
    fn sector_grammar() {
        assert_eq!(significators(ElectionCategory::Marriage), ("Venus", "Moon"));
        assert_eq!(significators(ElectionCategory::Surgery), ("Moon", "Saturn"));
    }
}
