//! The Synastry suite: one call that reads a pair of charts the way the
//! relationship-astrology tradition does, bundling every technique PARABOLA
//! knows into one report.
//!
//! Layers, all grounded in the astro-kb corpus:
//!
//! - **Overlay synastry** — degree-based cross aspects and house overlays
//!   (`sparse::compute_chart_comparison`), sign-based bonds and the classic
//!   luminary cross-checks (`synastry` in the astro layer).
//! - **The verdict** — the scored compatibility reading with strengths,
//!   challenges and a speakable summary (`connections::read_compatibility_in`),
//!   including the Vedic Ashtakoota (guna milan) when both Moons are known.
//! - **Composite chart** — the midpoint chart of the pair, read like a natal
//!   chart (`tropical::charts::compute_composite_chart` + `synastry::read_composite`).
//! - **Davison chart** — a real chart cast for the moment and place exactly
//!   midway between the two births (`tropical::charts::compute_davison_chart`).

use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::cases::{CaseChartInput, CaseChartRecord, InvestigationCase};
use crate::connections::{CompatibilityReading, find_person, find_self_chart, query_from_record};
use crate::knowledge_i18n;
use crate::sparse::{ChartComparison, compute_chart_comparison};
use crate::synastry::{
    CompositeReading, LuminaryCheck, PairChart, SignBond, luminary_checks, read_composite,
    sign_bonds,
};
use crate::tropical::charts::{
    CompositeChartReport, compute_composite_chart, compute_davison_chart,
};

/// Which extra techniques to run. Overlay and the verdict always run.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SynastryOptions {
    /// The midpoint composite chart, read like a natal chart. Default on.
    #[serde(default = "default_true")]
    pub composite: bool,
    /// The Davison chart at the midpoint of time and place.
    #[serde(default)]
    pub davison: bool,
}

impl Default for SynastryOptions {
    fn default() -> Self {
        Self {
            composite: true,
            davison: false,
        }
    }
}

fn default_true() -> bool {
    true
}

/// Everything the suite found about one pair.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SynastrySuiteReport {
    pub name_a: String,
    pub name_b: String,
    /// Overlay: cross aspects and house overlays, both directions.
    pub comparison: ChartComparison,
    /// The scored verdict: score 0..=100, strengths, challenges, spoken text,
    /// and the Vedic Ashtakoota when both Moons are known.
    pub compatibility: CompatibilityReading,
    /// Sign-based bonds between the personal planets (counting signs apart).
    pub sign_bonds: Vec<SignBond>,
    /// The classic checks: Moon on Sun, Sun on Ascendant, Venus with Mars...
    pub luminary_checks: Vec<LuminaryCheck>,
    /// The composite chart, when requested and computable.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub composite: Option<CompositeChartReport>,
    /// The composite read like a natal chart: its aspects and element balance.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub composite_reading: Option<CompositeReading>,
    /// The Davison chart, when requested and computable.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub davison: Option<CompositeChartReport>,
    /// Caveats: missing birth times or locations, skipped techniques.
    pub notes: Vec<String>,
}

/// Builds the suite from two saved chart records.
pub fn synastry_suite_from_records(
    a: &CaseChartRecord,
    b: &CaseChartRecord,
    name_a: &str,
    name_b: &str,
    options: &SynastryOptions,
) -> Result<SynastrySuiteReport, String> {
    let lang = knowledge_i18n::resolve_effective_kb_lang(None);
    let mut notes = Vec::new();

    // 1. Overlay: uncertainty-aware cross aspects + house overlays.
    let comparison = compute_chart_comparison(&query_from_record(a), &query_from_record(b));

    // 2. The verdict.
    let compatibility =
        crate::connections::read_compatibility_in(&comparison, name_a, name_b, &lang);

    // 3. Sign-based bonds and the classic checks, from the sparse charts.
    let pair_a = PairChart::from_sparse(&comparison.chart_a, name_a);
    let pair_b = PairChart::from_sparse(&comparison.chart_b, name_b);
    let bonds = sign_bonds(&pair_a, &pair_b);
    let checks = luminary_checks(&pair_a, &pair_b);

    for (ch, name) in [(a, name_a), (b, name_b)] {
        if ch.time_type == "UNKNOWN" || ch.month.is_none() {
            notes.push(format!(
                "{name}'s birth time is unknown: house overlays and angle contacts are left out."
            ));
        }
        if !ch.location_known || ch.lat.is_none() || ch.lon.is_none() {
            notes.push(format!(
                "{name}'s birth place is unknown: the charts were computed without a location."
            ));
        }
    }

    // 4. Composite and Davison need full charts at real coordinates.
    let full_a = full_analysis(a);
    let full_b = full_analysis(b);
    let (composite, composite_reading, davison) = match (&full_a, &full_b) {
        (Some(fa), Some(fb)) => {
            let hsys = if a.location_known { a.hsys.as_str() } else { "W" };
            let composite = options.composite.then(|| compute_composite_chart(fa, fb, hsys));
            let composite_reading =
                composite.as_ref().map(read_composite);
            let davison = if options.davison {
                match compute_davison_chart(fa, fb, hsys) {
                    Ok(d) => Some(d),
                    Err(e) => {
                        notes.push(format!("Davison chart skipped: {e}"));
                        None
                    }
                }
            } else {
                None
            };
            (composite, composite_reading, davison)
        }
        _ => {
            if options.composite {
                notes.push(
                    "Composite chart skipped: a birth place is missing, so the pair has no \
                     midpoint chart to cast."
                        .to_string(),
                );
            }
            if options.davison {
                notes.push(
                    "Davison chart skipped: a birth place is missing, so the midpoint place \
                     cannot be found."
                        .to_string(),
                );
            }
            (None, None, None)
        }
    };

    Ok(SynastrySuiteReport {
        name_a: name_a.to_string(),
        name_b: name_b.to_string(),
        comparison,
        compatibility,
        sign_bonds: bonds,
        luminary_checks: checks,
        composite,
        composite_reading,
        davison,
        notes,
    })
}

/// A full chart analysis for a saved record, or None when it cannot be cast
/// (no date, or no place to anchor the angles).
fn full_analysis(ch: &CaseChartRecord) -> Option<crate::analysis::FullChartAnalysis> {
    if ch.month.is_none() {
        return None;
    }
    let (lat, lon) = match (ch.location_known, ch.lat, ch.lon) {
        (true, Some(a), Some(b)) => (a, b),
        _ => return None,
    };
    let hsys = if ch.location_known { ch.hsys.as_str() } else { "W" };
    crate::analysis::compute_full_chart_analysis_with_options(
        ch.jd_ut,
        lat,
        lon,
        hsys,
        ch.sidereal_ayanamsa,
        ch.sidereal_config.as_ref(),
        &[],
        None,
    )
    .ok()
}

/// Resolves two people by name (or "me" for the user's own chart) and runs
/// the suite. The same resolution the compatibility verdict uses.
pub fn synastry_suite_between(
    cases_root: &Path,
    profile_link: Option<(&str, &str)>,
    person_a: Option<&str>,
    person_b: &str,
    options: &SynastryOptions,
) -> Result<SynastrySuiteReport, String> {
    let resolve = |who: Option<&str>| -> Result<(String, CaseChartRecord), String> {
        match who {
            Some(w) if !is_me(w) => find_person(cases_root, w)
                .map(|(case, ch)| (case.title, ch))
                .ok_or_else(|| format!("I couldn't find {w} in PARABOLA.")),
            _ => find_self_chart(cases_root, profile_link)
                .map(|(_, ch)| ("You".to_string(), ch))
                .ok_or_else(|| {
                    "I don't know your birth details yet. Add yourself first.".to_string()
                }),
        }
    };
    let (name_a, a) = resolve(person_a)?;
    let (name_b, b) = resolve(Some(person_b))?;
    synastry_suite_from_records(&a, &b, &name_a, &name_b, options)
}

fn is_me(name: &str) -> bool {
    matches!(
        name.trim().to_ascii_lowercase().as_str(),
        "" | "me" | "myself" | "i" | "you" | "self" | "mine" | "my chart"
    )
}

/// One side of a synastry pair: either a saved chart (case id + chart id) or
/// raw birth data that has not been saved. The GUI sends saved refs; scripts
/// and voice send names; raw refs let any moment be compared without saving.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct SynastryChartRef {
    /// Saved chart: the case that holds it.
    #[serde(default)]
    pub case_id: Option<String>,
    /// Saved chart: the chart inside that case.
    #[serde(default)]
    pub chart_id: Option<String>,
    /// Raw chart: display name.
    #[serde(default)]
    pub label: Option<String>,
    #[serde(default)]
    pub year: Option<i32>,
    #[serde(default)]
    pub month: Option<u32>,
    #[serde(default)]
    pub day: Option<u32>,
    /// "EXACT" | "SUNRISE" | "NOON" | "UNKNOWN"; defaults to EXACT when a
    /// time string or jd is given.
    #[serde(default)]
    pub time_type: Option<String>,
    #[serde(default)]
    pub time_str: Option<String>,
    /// Julian Day of birth (UT), when known exactly.
    #[serde(default)]
    pub jd_ut: Option<f64>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
    #[serde(default)]
    pub hsys: Option<String>,
    #[serde(default)]
    pub sidereal_ayanamsa: Option<i32>,
}

impl SynastryChartRef {
    /// Resolves the ref to a display name and a chart record, saving nothing.
    pub fn resolve(
        &self,
        cases_root: &Path,
    ) -> Result<(String, CaseChartRecord), String> {
        if let (Some(case_id), Some(chart_id)) = (&self.case_id, &self.chart_id) {
            let case = crate::cases::get_case_in_dir(cases_root, case_id)
                .ok_or_else(|| format!("No case with id '{case_id}'."))?;
            let ch = case
                .charts
                .iter()
                .find(|c| c.id == *chart_id)
                .cloned()
                .ok_or_else(|| format!("No chart with id '{chart_id}' in case '{case_id}'."))?;
            let name = if ch.label.trim().is_empty() {
                case.title.clone()
            } else {
                ch.label.clone()
            };
            return Ok((name, ch));
        }
        let jd = self
            .jd_ut
            .filter(|v| v.is_finite() && *v > 0.0)
            .ok_or_else(|| {
                "A synastry chart needs a saved case/chart id, or birth data with a Julian Day."
                    .to_string()
            })?;
        let time_type = self.time_type.clone().unwrap_or_else(|| {
            if self.time_str.is_some() {
                "EXACT".to_string()
            } else {
                "UNKNOWN".to_string()
            }
        });
        let input = CaseChartInput {
            label: self
                .label
                .clone()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or_else(|| "Chart".to_string()),
            year: self.year.unwrap_or(2000),
            month: self.month,
            day: self.day,
            time_type,
            time_str: self.time_str.clone(),
            lat: self.lat,
            lon: self.lon,
            hsys: self.hsys.clone().unwrap_or_else(|| "P".to_string()),
            sidereal_ayanamsa: self.sidereal_ayanamsa,
            jd_ut_override: Some(jd),
            ..Default::default()
        };
        let record = crate::cases::build_chart_record(Path::new("/nonexistent"), input)
            .map_err(|e| format!("Could not build the chart: {e}"))?;
        let name = self
            .label
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| record.label.clone());
        Ok((name, record))
    }
}

/// Runs the suite over two refs, which may mix saved and raw charts.
pub fn synastry_suite_from_refs(
    cases_root: &Path,
    a: &SynastryChartRef,
    b: &SynastryChartRef,
    options: &SynastryOptions,
) -> Result<SynastrySuiteReport, String> {
    let (name_a, ra) = a.resolve(cases_root)?;
    let (name_b, rb) = b.resolve(cases_root)?;
    synastry_suite_from_records(&ra, &rb, &name_a, &name_b, options)
}

/// Looks a pair up inside one case by chart index (0-based) or label.
pub fn synastry_suite_in_case(
    case: &InvestigationCase,
    a: &str,
    b: &str,
    options: &SynastryOptions,
) -> Result<SynastrySuiteReport, String> {
    let pick = |what: &str| -> Result<CaseChartRecord, String> {
        if let Ok(idx) = what.trim().parse::<usize>() {
            return case
                .charts
                .get(idx)
                .cloned()
                .ok_or_else(|| format!("{what} is not a chart index in this case (0..={}).", case.charts.len().saturating_sub(1)));
        }
        case.charts
            .iter()
            .find(|c| c.label.eq_ignore_ascii_case(what.trim()))
            .cloned()
            .ok_or_else(|| format!("No chart labelled '{what}' in this case."))
    };
    let ca = pick(a)?;
    let cb = pick(b)?;
    let na = if ca.label.is_empty() { "Chart A" } else { &ca.label };
    let nb = if cb.label.is_empty() { "Chart B" } else { &cb.label };
    synastry_suite_from_records(&ca, &cb, na, nb, options)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn options_default_to_composite_only() {
        let o = SynastryOptions::default();
        assert!(o.composite);
        assert!(!o.davison);
    }

    #[test]
    fn is_me_recognises_the_user() {
        assert!(is_me("me"));
        assert!(is_me(" MYSELF "));
        assert!(!is_me("Ana"));
    }

    #[test]
    fn suite_computes_from_real_births() {
        use crate::cases::{
            CaseChartInput, create_case_in_dir, get_case_in_dir, upsert_case_chart_in_dir,
        };
        let root = std::env::temp_dir().join(format!("parabola_synastry_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let ana = CaseChartInput {
            id: Some("ana".into()),
            label: "Ana".into(),
            year: 1990,
            month: Some(3),
            day: Some(3),
            time_type: "EXACT".into(),
            time_str: Some("19:30".into()),
            location_name: Some("Lagos".into()),
            timezone: Some("Africa/Lagos".into()),
            lat: Some(6.5244),
            lon: Some(3.3792),
            ..Default::default()
        };
        let ben = CaseChartInput {
            id: Some("ben".into()),
            label: "Ben".into(),
            year: 1991,
            month: Some(6),
            day: Some(15),
            time_type: "EXACT".into(),
            time_str: Some("08:15".into()),
            location_name: Some("Berlin".into()),
            timezone: Some("Europe/Berlin".into()),
            lat: Some(52.52),
            lon: Some(13.405),
            ..Default::default()
        };
        let c = create_case_in_dir(&root, "Pair", "relationship", "", vec![], None, Some(ana))
            .expect("create case");
        upsert_case_chart_in_dir(&root, &c.id, ben).expect("upsert chart");
        let case = get_case_in_dir(&root, &c.id).expect("get case");

        let suite = synastry_suite_in_case(
            &case,
            "Ana",
            "Ben",
            &SynastryOptions {
                composite: true,
                davison: true,
            },
        )
        .expect("suite");

        assert_eq!(suite.name_a, "Ana");
        assert_eq!(suite.name_b, "Ben");
        // The five personal planets always bond by sign, whatever the signs are.
        assert_eq!(suite.sign_bonds.len(), 5);
        assert!((1..=99).contains(&suite.compatibility.score));
        // Two full charts share at least the ten classical bodies.
        let comp = suite.composite.as_ref().expect("composite computed");
        assert!(comp.bodies.len() >= 10, "composite bodies: {}", comp.bodies.len());
        assert!(!comp.cusps.is_empty());
        let dav = suite.davison.as_ref().expect("davison computed");
        let ja = case.charts[0].jd_ut;
        let jb = case.charts[1].jd_ut;
        assert!(
            (dav.jd_ut - (ja + jb) / 2.0).abs() < 1e-6,
            "davison jd {} not the midpoint of {} and {}",
            dav.jd_ut,
            ja,
            jb
        );
        std::fs::remove_dir_all(&root).ok();
    }
}