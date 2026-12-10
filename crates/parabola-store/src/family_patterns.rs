//! Chart-derived views of a case: placements repeating down a family tree, and
//! spreadsheets tabulated from the case's charts.

use serde::{Deserialize, Serialize};

use crate::analysis::{FullChartAnalysis, compute_full_chart_analysis_with_options};
use crate::cases::{CaseChartRecord, InvestigationCase, family_generations};

const SIGNS: [&str; 12] = [
    "Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius",
    "Capricorn", "Aquarius", "Pisces",
];
const PATTERN_BODIES: [&str; 7] = ["Sun", "Moon", "Mercury", "Venus", "Mars", "Jupiter", "Saturn"];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FamilyPattern {
    pub body: String,
    pub sign: String,
    pub chart_ids: Vec<String>,
    pub generations: Vec<u32>,
    pub description: String,
}

fn sign_of(lon: f64) -> &'static str {
    SIGNS[((lon.rem_euclid(360.0) / 30.0).floor() as usize) % 12]
}

fn analyze(c: &CaseChartRecord) -> Option<FullChartAnalysis> {
    let (lat, lon) = match (c.location_known, c.lat, c.lon) {
        (true, Some(a), Some(b)) => (a, b),
        _ => (0.0, 0.0),
    };
    let hsys = if c.location_known { c.hsys.as_str() } else { "W" };
    compute_full_chart_analysis_with_options(
        c.jd_ut,
        lat,
        lon,
        hsys,
        c.sidereal_ayanamsa,
        c.sidereal_config.as_ref(),
        &[],
        None,
    )
    .ok()
}

fn body_lon(a: &FullChartAnalysis, chart: &CaseChartRecord, body: &str) -> Option<f64> {
    match body {
        "Ascendant" => (chart.has_houses && chart.location_known).then_some(a.asc),
        "MC" => (chart.has_houses && chart.location_known).then_some(a.mc),
        _ => a.planets.iter().find(|p| p.name == body).map(|p| p.lon),
    }
}

/// (body, sign) placements shared by family members from at least two generations.
pub fn compute_family_patterns(case: &InvestigationCase) -> Vec<FamilyPattern> {
    let gens = family_generations(case);
    let members: Vec<(&CaseChartRecord, u32, FullChartAnalysis)> = gens
        .iter()
        .filter_map(|(id, g)| {
            let c = case.charts.iter().find(|c| &c.id == id)?;
            Some((c, *g, analyze(c)?))
        })
        .collect();
    let mut out = Vec::new();
    for body in PATTERN_BODIES.iter().copied().chain(["Ascendant"]) {
        for sign in SIGNS {
            let hits: Vec<_> = members
                .iter()
                .filter(|(c, _, a)| body_lon(a, c, body).is_some_and(|l| sign_of(l) == sign))
                .collect();
            let mut generations: Vec<u32> = hits.iter().map(|(_, g, _)| *g).collect();
            generations.sort_unstable();
            generations.dedup();
            if hits.len() < 2 || generations.len() < 2 {
                continue;
            }
            let names: Vec<_> = hits.iter().map(|(c, _, _)| c.label.as_str()).collect();
            out.push(FamilyPattern {
                body: body.into(),
                sign: sign.into(),
                chart_ids: hits.iter().map(|(c, _, _)| c.id.clone()).collect(),
                description: format!(
                    "{body} in {sign} runs through {} generations ({})",
                    generations.len(),
                    names.join(", ")
                ),
                generations,
            });
        }
    }
    out.sort_by(|a, b| {
        b.chart_ids.len().cmp(&a.chart_ids.len()).then(b.generations.len().cmp(&a.generations.len()))
    });
    out
}

/// One row per chart with the requested fields: `label`, `date`, `year`, `place`, `lat`,
/// `lon`, or `<Body> sign` / `<Body> degree` (absolute longitude) for any planet,
/// `Ascendant` or `MC`. Unknown fields are refused so typos do not become empty columns.
pub fn build_case_chart_sheet(
    case: &InvestigationCase,
    fields: &[String],
) -> Result<(Vec<String>, Vec<Vec<String>>), String> {
    for f in fields {
        let ok = matches!(f.as_str(), "label" | "date" | "year" | "place" | "lat" | "lon")
            || f.strip_suffix(" sign").or_else(|| f.strip_suffix(" degree")).is_some();
        if !ok {
            return Err(format!("Unknown sheet field '{f}'"));
        }
    }
    let needs_sky = fields.iter().any(|f| f.ends_with(" sign") || f.ends_with(" degree"));
    let rows = case
        .charts
        .iter()
        .map(|c| {
            let a = if needs_sky { analyze(c) } else { None };
            fields
                .iter()
                .map(|f| match f.as_str() {
                    "label" => c.label.clone(),
                    "date" => c.date_display.clone(),
                    "year" => c.year.to_string(),
                    "place" => c.location_name.clone().unwrap_or_default(),
                    "lat" => c.lat.filter(|_| c.location_known).map(|v| format!("{v:.4}")).unwrap_or_default(),
                    "lon" => c.lon.filter(|_| c.location_known).map(|v| format!("{v:.4}")).unwrap_or_default(),
                    other => {
                        let (body, want_sign) = match other.strip_suffix(" sign") {
                            Some(b) => (b, true),
                            None => (other.trim_end_matches(" degree"), false),
                        };
                        a.as_ref()
                            .and_then(|a| body_lon(a, c, body))
                            .map(|l| if want_sign { sign_of(l).to_string() } else { format!("{:.2}", l.rem_euclid(360.0)) })
                            .unwrap_or_default()
                    }
                })
                .collect()
        })
        .collect();
    Ok((fields.to_vec(), rows))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cases::*;

    fn chart(id: &str, label: &str, year: i32) -> CaseChartInput {
        CaseChartInput {
            id: Some(id.into()),
            label: label.into(),
            role: "natal".into(),
            year,
            month: Some(7),
            day: Some(12), // Sun in Cancer every year
            time_type: "NOON".into(),
            ..Default::default()
        }
    }

    fn link(a: &str, b: &str, kind: FamilyLinkKind) -> FamilyLink {
        FamilyLink { from_chart_id: a.into(), to_chart_id: b.into(), kind }
    }

    #[test]
    fn family_tree_and_sheets_round_trip() {
        let root = std::env::temp_dir().join(format!("parabola_family_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let c = create_case_in_dir(&root, "Fam", "person", "", vec![], None, Some(chart("gran", "Gran", 1950))).unwrap();
        upsert_case_chart_in_dir(&root, &c.id, chart("mom", "Mom", 1975)).unwrap();
        upsert_case_chart_in_dir(&root, &c.id, chart("ana", "Ana", 2000)).unwrap();
        upsert_case_chart_in_dir(&root, &c.id, chart("dad", "Dad", 1973)).unwrap();

        use FamilyLinkKind::*;
        assert!(set_case_family_links_in_dir(&root, &c.id, vec![link("mom", "mom", Parent)]).is_err());
        assert!(set_case_family_links_in_dir(&root, &c.id, vec![link("mom", "nobody", Parent)]).is_err());
        assert!(
            set_case_family_links_in_dir(&root, &c.id, vec![link("gran", "mom", Parent), link("mom", "gran", Parent)]).is_err(),
            "cycle"
        );
        let c = set_case_family_links_in_dir(
            &root,
            &c.id,
            vec![link("gran", "mom", Parent), link("mom", "ana", Parent), link("dad", "mom", Partner)],
        )
        .unwrap();
        assert_eq!(c.family_links.len(), 3);
        let gens: std::collections::HashMap<_, _> = family_generations(&c).into_iter().collect();
        assert_eq!((gens["gran"], gens["mom"], gens["dad"], gens["ana"]), (0, 1, 1, 2));

        let sun = compute_family_patterns(&c).into_iter().find(|p| p.body == "Sun" && p.sign == "Cancer").unwrap();
        assert_eq!(sun.chart_ids.len(), 4);
        assert_eq!(sun.generations, vec![0, 1, 2]);

        let (cols, rows) = build_case_chart_sheet(&c, &["label".into(), "Sun sign".into(), "Sun degree".into()]).unwrap();
        assert_eq!(cols.len(), 3);
        assert_eq!(rows.len(), 4);
        assert!(rows.iter().all(|r| r[1] == "Cancer" && r[2].parse::<f64>().is_ok()));
        assert!(build_case_chart_sheet(&c, &["bogus".into()]).is_err());

        // Deleting a chart prunes its links.
        let c = delete_case_chart_in_dir(&root, &c.id, "dad").unwrap();
        assert_eq!(c.family_links.len(), 2);

        let c = upsert_case_sheet_in_dir(&root, &c.id, None, "Suns", cols, vec![vec!["x".into()]], None).unwrap();
        let bad = crate::cases::SheetSource { url: "file:///etc/passwd".into(), format: "csv".into(), last_fetched_utc: None };
        assert!(upsert_case_sheet_in_dir(&root, &c.id, None, "Feed", vec!["a".into()], vec![], Some(bad)).is_err());
        let good = crate::cases::SheetSource { url: "https://stooq.com/q/d/l/?s=spy.us&i=d".into(), format: "csv".into(), last_fetched_utc: None };
        let c2 = upsert_case_sheet_in_dir(&root, &c.id, None, "Feed", vec!["a".into()], vec![], Some(good.clone())).unwrap();
        let feed = c2.sheets.iter().find(|s| s.title == "Feed").unwrap();
        assert_eq!(feed.source.as_ref(), Some(&good));
        crate::cases::delete_case_sheet_in_dir(&root, &c.id, &feed.id.clone()).unwrap();
        assert_eq!(c.sheets.len(), 1);
        assert_eq!(c.sheets[0].rows[0].len(), 3, "rows padded to column count");
        let sid = c.sheets[0].id.clone();
        let c = delete_case_sheet_in_dir(&root, &c.id, &sid).unwrap();
        assert!(c.sheets.is_empty());
        let tid = list_trash_in_cases_dir(&root).into_iter().find(|e| e.kind == "sheet").unwrap().trash_id;
        let c = restore_trash_item_in_cases_dir(&root, &tid).map(|_| get_case_in_dir(&root, &c.id).unwrap()).unwrap();
        assert_eq!(c.sheets.len(), 1, "restored from the Recovery Bin");
        let _ = std::fs::remove_dir_all(&root);
    }
}
