//! Connections: the features that help people find each other.
//!
//! - [`read_compatibility`] turns a synastry comparison into a plain-language,
//!   speakable reading ("the arc of your lives, together").
//! - [`add_person_from_text`] saves a chart from spoken or typed birth details.
//! - [`save_moment`] names and saves the chart of this moment, here.
//!
//! All three back intents, so voice assistants, scripts and the UI share them.

use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::cases::{CaseChartInput, CaseChartRecord, InvestigationCase};
use crate::sparse::{ChartComparison, SparseChartQuery};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatibilityReading {
    pub name_a: String,
    pub name_b: String,
    /// 0..=100.
    pub score: u8,
    pub verdict: String,
    /// What draws and holds them together, strongest first.
    pub strengths: Vec<String>,
    /// What they will need to work on, strongest first.
    pub challenges: Vec<String>,
    /// Caveats, such as a missing birth time.
    pub notes: Vec<String>,
    /// The whole reading as a few sentences to read aloud.
    pub spoken: String,
}

fn importance(body: &str) -> f64 {
    match body {
        "Sun" | "Moon" | "Venus" => 3.0,
        "Mars" => 2.5,
        "Mercury" | "Jupiter" | "Saturn" => 1.5,
        "Ascendant" | "ASC" => 2.5,
        "Uranus" | "Neptune" | "Pluto" => 0.8,
        _ => 0.6,
    }
}

fn is_hard_body(body: &str) -> bool {
    matches!(body, "Mars" | "Saturn" | "Uranus" | "Neptune" | "Pluto")
}

/// Plain words for the pair, in harmony or under tension.
fn pair_meaning(a: &str, b: &str, harmonious: bool) -> Option<&'static str> {
    let (x, y) = if a <= b { (a, b) } else { (b, a) };
    Some(match ((x, y), harmonious) {
        (("Moon", "Sun"), true) => "you understand each other at a gut level",
        (("Moon", "Sun"), false) => "what one needs and what the other wants can pull apart",
        (("Moon", "Moon"), true) => "you feel at home with each other",
        (("Moon", "Moon"), false) => "your moods run on different rhythms",
        (("Mars", "Venus"), true) => "strong romantic and physical chemistry",
        (("Mars", "Venus"), false) => "hot attraction that can spark friction",
        (("Sun", "Venus"), true) => "real affection and admiration",
        (("Sun", "Venus"), false) => "affection, with different ideas of how to show it",
        (("Moon", "Venus"), true) => "tenderness comes easily",
        (("Moon", "Venus"), false) => "love is there, but feelings can get hurt",
        (("Venus", "Venus"), true) => "you love the same things",
        (("Venus", "Venus"), false) => "your tastes differ",
        (("Mars", "Mars"), true) => "you energise each other",
        (("Mars", "Mars"), false) => "you can clash over who leads",
        (("Sun", "Sun"), true) => "kindred spirits",
        (("Sun", "Sun"), false) => "two strong wills",
        (("Mars", "Moon"), true) => "protective, passionate care",
        (("Mars", "Moon"), false) => "quick tempers meet tender feelings",
        (("Mars", "Sun"), true) => "you spur each other on",
        (("Mars", "Sun"), false) => "competition can creep in",
        (("Mercury", "Mercury"), true) | (("Mercury", "Sun"), true) | (("Mercury", "Moon"), true) => {
            "conversation flows"
        }
        (("Mercury", "Mercury"), false) | (("Mercury", "Sun"), false) | (("Mercury", "Moon"), false) => {
            "you can talk past each other"
        }
        (("Jupiter", _), true) | ((_, "Jupiter"), true) => "generosity and good luck together",
        (("Jupiter", _), false) | ((_, "Jupiter"), false) => "you can bring out each other's excesses",
        (("Saturn", _), true) | ((_, "Saturn"), true) => "staying power: this bond is built to last",
        (("Saturn", _), false) | ((_, "Saturn"), false) => "duty and distance can weigh on the bond",
        _ => return None,
    })
}

fn possessive(name: &str) -> String {
    if name.eq_ignore_ascii_case("you") {
        "your".to_string()
    } else if name.ends_with('s') {
        format!("{name}'")
    } else {
        format!("{name}'s")
    }
}

fn aspect_verb(aspect: &str) -> &'static str {
    match aspect {
        "Conjunction" => "joins",
        "Opposition" => "faces",
        "Trine" => "harmonises with",
        "Square" => "challenges",
        "Sextile" => "supports",
        _ => "meets",
    }
}

/// Reads a comparison of A's chart with B's as a compatibility verdict.
pub fn read_compatibility(cmp: &ChartComparison, name_a: &str, name_b: &str) -> CompatibilityReading {
    let mut sum = 0.0;
    let mut strengths: Vec<(f64, String)> = Vec::new();
    let mut challenges: Vec<(f64, String)> = Vec::new();

    for asp in &cmp.cross_aspects {
        let (a, b) = (asp.body_a.as_str(), asp.body_b.as_str());
        let max_orb = match asp.aspect_name.as_str() {
            "Conjunction" | "Opposition" => 8.0,
            "Trine" | "Square" => 6.0,
            "Sextile" => 4.0,
            _ => 3.0,
        };
        let tightness = (1.0 - 0.6 * asp.orb_deg / max_orb).clamp(0.2, 1.0);
        let certainty = if asp.certain { 1.0 } else { 0.5 };
        let pair = importance(a) * importance(b) / 9.0;
        let lovers = matches!((a, b), ("Venus", "Mars") | ("Mars", "Venus"));
        let valence = match asp.aspect_name.as_str() {
            "Trine" => 1.0,
            "Sextile" => 0.8,
            "Conjunction" if lovers => 1.0,
            "Conjunction" if a == "Saturn" || b == "Saturn" => 0.3,
            "Conjunction" if is_hard_body(a) || is_hard_body(b) => -0.2,
            "Conjunction" => 0.9,
            // Oppositions attract as much as they strain.
            "Opposition" if lovers => 0.4,
            "Opposition" => -0.3,
            "Square" => -0.7,
            _ => -0.3,
        };
        let w = valence * pair * tightness * certainty;
        sum += w;
        let harmonious = valence > 0.0;
        if let Some(meaning) = pair_meaning(a, b, harmonious) {
            let line = format!(
                "{} {} {} {}: {meaning}",
                possessive(name_a),
                a,
                aspect_verb(&asp.aspect_name),
                format!("{} {}", possessive(name_b), b),
            );
            let line = capitalise(&line);
            if harmonious {
                strengths.push((w, line));
            } else {
                challenges.push((-w, line));
            }
        }
    }

    // Lights and lovers falling in each other's houses of romance (5) and
    // partnership (7).
    for ov in cmp.b_in_a_houses.iter().chain(cmp.a_in_b_houses.iter()) {
        if !matches!(ov.body_name.as_str(), "Sun" | "Moon" | "Venus" | "Mars" | "Jupiter") {
            continue;
        }
        let (guest, host) = if ov.owner == "A" { (name_b, name_a) } else { (name_a, name_b) };
        let what = match ov.house {
            7 => "house of partnership",
            5 => "house of romance",
            _ => continue,
        };
        let w = 0.5 * importance(&ov.body_name) / 3.0;
        sum += w;
        strengths.push((
            w,
            capitalise(&format!(
                "{} {} falls in {} {what}",
                possessive(guest),
                ov.body_name,
                possessive(host)
            )),
        ));
    }

    let score = (50.0 + 50.0 * (sum / 5.0).tanh()).round().clamp(1.0, 99.0) as u8;
    let verdict = match score {
        80.. => "a rare, natural match",
        65..=79 => "a warm, promising match",
        50..=64 => "a real connection, with things to work on",
        35..=49 => "a challenging match that can grow you both",
        _ => "a tough match",
    }
    .to_string();

    strengths.sort_by(|x, y| y.0.total_cmp(&x.0));
    challenges.sort_by(|x, y| y.0.total_cmp(&x.0));
    let strengths: Vec<String> = strengths.into_iter().map(|(_, s)| s).take(5).collect();
    let challenges: Vec<String> = challenges.into_iter().map(|(_, s)| s).take(3).collect();

    let mut notes = Vec::new();
    for (chart, name) in [(&cmp.chart_a, name_a), (&cmp.chart_b, name_b)] {
        if !chart.has_houses {
            notes.push(format!(
                "Without {} birth time and place, the Moon and houses are approximate.",
                possessive(name)
            ));
        }
    }

    let mut spoken = format!("{name_a} and {name_b}: {score} out of 100, {verdict}.");
    if let Some(s) = strengths.first() {
        spoken.push_str(&format!(" Strongest: {s}."));
    }
    if let Some(s) = strengths.get(1) {
        spoken.push_str(&format!(" Also, {}.", lower_first(s)));
    }
    if let Some(c) = challenges.first() {
        spoken.push_str(&format!(" Watch for: {}.", lower_first(c)));
    }
    if let Some(n) = notes.first() {
        spoken.push(' ');
        spoken.push_str(n);
    }

    CompatibilityReading {
        name_a: name_a.to_string(),
        name_b: name_b.to_string(),
        score,
        verdict,
        strengths,
        challenges,
        notes,
        spoken,
    }
}

fn capitalise(s: &str) -> String {
    let mut c = s.chars();
    match c.next() {
        Some(f) => f.to_uppercase().collect::<String>() + c.as_str(),
        None => String::new(),
    }
}

fn lower_first(s: &str) -> String {
    // Keep names capitalised: only lower "Your".
    s.strip_prefix("Your ").map(|r| format!("your {r}")).unwrap_or_else(|| s.to_string())
}

/// The chart that a saved record was cast from, as a comparison query.
pub fn query_from_record(r: &CaseChartRecord) -> SparseChartQuery {
    SparseChartQuery {
        year: r.year,
        month: r.month,
        day: r.day,
        time_type: r.time_type.clone(),
        time_str: r.time_str.clone(),
        location_name: r.location_name.clone(),
        lat: r.lat,
        lon: r.lon,
        timezone: r.timezone.clone(),
        hsys: r.hsys.clone(),
        sidereal_ayanamsa: r.sidereal_ayanamsa,
        body_ids: vec![],
        sidereal_config: r.sidereal_config.clone(),
    }
}

fn is_me(name: &str) -> bool {
    matches!(
        name.trim().to_ascii_lowercase().as_str(),
        "" | "me" | "myself" | "i" | "you" | "self" | "mine" | "my chart"
    )
}

/// The user's own chart: the profile's linked chart, else any chart marked
/// as "self".
pub fn find_self_chart(
    cases_root: &Path,
    profile_link: Option<(&str, &str)>,
) -> Option<(InvestigationCase, CaseChartRecord)> {
    if let Some((case_id, chart_id)) = profile_link
        && let Some(case) = crate::cases::get_case_in_dir(cases_root, case_id)
        && let Some(ch) = case.charts.iter().find(|c| c.id == chart_id).cloned()
    {
        return Some((case, ch));
    }
    for summary in crate::cases::list_cases_in_dir(cases_root) {
        if let Some(case) = crate::cases::get_case_in_dir(cases_root, &summary.id)
            && let Some(ch) = case
                .charts
                .iter()
                .find(|c| c.subject_designation.eq_ignore_ascii_case("self"))
                .cloned()
        {
            return Some((case, ch));
        }
    }
    None
}

fn primary_chart(case: &InvestigationCase) -> Option<CaseChartRecord> {
    case.primary_chart_id
        .as_deref()
        .and_then(|id| case.charts.iter().find(|c| c.id == id))
        .or_else(|| case.charts.iter().find(|c| c.role == "natal"))
        .or_else(|| case.charts.first())
        .cloned()
}

/// A saved person by case id, case title or chart label (exact match first,
/// then a prefix such as a first name).
pub fn find_person(cases_root: &Path, who: &str) -> Option<(InvestigationCase, CaseChartRecord)> {
    let want = who.trim().to_lowercase();
    if want.is_empty() {
        return None;
    }
    let summaries = crate::cases::list_cases_in_dir(cases_root);
    let load = |id: &str| crate::cases::get_case_in_dir(cases_root, id);
    if let Some(case) = load(who.trim())
        && let Some(ch) = primary_chart(&case)
    {
        return Some((case, ch));
    }
    let mut prefix_hit = None;
    for s in &summaries {
        let title = s.title.trim().to_lowercase();
        if title == want {
            let case = load(&s.id)?;
            let ch = primary_chart(&case)?;
            return Some((case, ch));
        }
        if prefix_hit.is_none() && title.starts_with(&format!("{want} ")) {
            prefix_hit = Some(s.id.clone());
        }
    }
    let case = load(&prefix_hit?)?;
    let ch = primary_chart(&case)?;
    Some((case, ch))
}

/// Compatibility between two people named as the user would say them:
/// "me" (or nothing) means the user's own chart.
pub fn compatibility_between(
    cases_root: &Path,
    profile_link: Option<(&str, &str)>,
    person_a: Option<&str>,
    person_b: &str,
) -> Result<CompatibilityReading, String> {
    let resolve = |who: Option<&str>| -> Result<(String, CaseChartRecord), String> {
        match who {
            Some(w) if !is_me(w) => find_person(cases_root, w)
                .map(|(case, ch)| (case.title, ch))
                .ok_or_else(|| {
                    format!("I couldn't find {w} in PARABOLA. Add their birth details first.")
                }),
            _ => find_self_chart(cases_root, profile_link)
                .map(|(_, ch)| ("You".to_string(), ch))
                .ok_or_else(|| {
                    "I don't know your birth details yet. Add yourself first, for example: \
                     add me to PARABOLA, born the 3rd of March 1990 at 7:30 pm in Lagos."
                        .to_string()
                }),
        }
    };
    let (name_a, a) = resolve(person_a)?;
    let (name_b, b) = resolve(Some(person_b))?;
    let cmp = crate::sparse::compute_chart_comparison(&query_from_record(&a), &query_from_record(&b));
    Ok(read_compatibility(&cmp, &name_a, &name_b))
}

/// Saves a person from free text such as "Ana, born 3 March 1990 at 7:30 pm
/// in Lagos". [`name`] overrides the parsed name; `is_self` marks the chart
/// as the user's own.
pub fn add_person_from_text(
    cases_root: &Path,
    text: &str,
    name: Option<&str>,
    is_self: bool,
) -> Result<InvestigationCase, String> {
    let batch = crate::rival_import::parse_import_text(text, Some("voice"), None)?;
    let draft = batch
        .entries
        .first()
        .ok_or_else(|| "I couldn't hear a birth date in that. Try: born the 3rd of March 1990.".to_string())?;
    let name = name
        .map(str::trim)
        .filter(|n| !n.is_empty() && !is_me(n))
        .map(str::to_string)
        .or_else(|| Some(draft.subject_name.trim().to_string()).filter(|n| !n.is_empty()))
        .unwrap_or_else(|| if is_self { "Me".to_string() } else { "New person".to_string() });
    let mut input: CaseChartInput = draft.to_case_chart_input();
    input.label = name.clone();
    input.role = "natal".to_string();
    input.subject_designation = Some(if is_self { "self" } else { "personal" }.to_string());
    crate::cases::create_case_in_dir(
        cases_root,
        &name,
        "person",
        "",
        vec![],
        None,
        Some(input),
    )
}

/// Where and when a moment is saved.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MomentPlace {
    pub lat: f64,
    pub lon: f64,
    pub location_name: String,
    pub timezone: String,
}

/// Names and saves the chart of `jd_ut` at `place` as a new event case.
/// Without a name it is called after its time and place.
pub fn save_moment(
    cases_root: &Path,
    name: Option<&str>,
    jd_ut: f64,
    place: &MomentPlace,
) -> Result<InvestigationCase, String> {
    let utc = crate::ops::jd_to_utc(jd_ut);
    let local = place
        .timezone
        .parse::<chrono_tz::Tz>()
        .map(|tz| chrono::TimeZone::from_utc_datetime(&tz, &utc).naive_local())
        .unwrap_or(utc);
    use chrono::{Datelike, Timelike};
    let title = name
        .map(str::trim)
        .filter(|n| !n.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| {
            let place_part = if place.location_name.trim().is_empty() {
                String::new()
            } else {
                format!(" · {}", place.location_name.trim())
            };
            format!("Moment {}{place_part}", local.format("%-d %b %Y, %H:%M"))
        });
    // Through serde so every other field takes its declared default.
    let input: CaseChartInput = serde_json::from_value(serde_json::json!({
        "label": title,
        "role": "event",
        "year": local.year(),
        "month": local.month(),
        "day": local.day(),
        "timeType": "EXACT",
        "timeStr": format!("{:02}:{:02}:{:02}", local.hour(), local.minute(), local.second()),
        "locationName": Some(place.location_name.clone()).filter(|s| !s.trim().is_empty()),
        "timezone": Some(place.timezone.clone()).filter(|s| !s.trim().is_empty()),
        "lat": place.lat,
        "lon": place.lon,
        "hsys": "P",
        "jdUtOverride": jd_ut,
        "sourceFormat": "moment",
        "subjectDesignation": "event",
    }))
    .map_err(|e| e.to_string())?;
    crate::cases::create_case_in_dir(cases_root, &title, "event", "", vec!["moment".to_string()], None, Some(input))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp() -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!(
            "parabola_connections_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn voice_flow_adds_people_reads_compatibility_and_saves_moments() {
        let root = tmp();
        // No self chart yet: a spoken, helpful error.
        let err = compatibility_between(&root, None, None, "Ana").unwrap_err();
        assert!(err.contains("Ana") || err.contains("Add yourself"), "{err}");

        let me = add_person_from_text(&root, "born 15 May 1990 at 14:30 in London", Some("me"), true).unwrap();
        assert_eq!(me.charts[0].subject_designation, "self");
        let ana = add_person_from_text(&root, "Ana, born 3 March 1991 at 7:30 pm in Lagos", None, false).unwrap();
        assert_eq!(ana.title, "Ana");

        let r = compatibility_between(&root, None, Some("me"), "ana").unwrap();
        assert_eq!(r.name_a, "You");
        assert_eq!(r.name_b, "Ana");
        assert!((1..=99).contains(&r.score));
        assert!(!r.verdict.is_empty());
        assert!(r.spoken.starts_with("You and Ana:"), "{}", r.spoken);
        assert!(!r.strengths.is_empty() || !r.challenges.is_empty());

        let m = save_moment(
            &root,
            None,
            2_460_000.5,
            &MomentPlace {
                lat: 51.5,
                lon: -0.12,
                location_name: "London".into(),
                timezone: "Europe/London".into(),
            },
        )
        .unwrap();
        assert!(m.title.starts_with("Moment ") && m.title.ends_with(" · London"), "{}", m.title);
        assert!((m.charts[0].jd_ut - 2_460_000.5).abs() < 1e-6);
        let named = save_moment(&root, Some("Our first date"), 2_460_000.5, &MomentPlace::default()).unwrap();
        assert_eq!(named.title, "Our first date");
        std::fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn dsl_forms_parse() {
        use crate::intent::{Command, parse_intent_string};
        match parse_intent_string(r#"Compatibility("Ana")"#).unwrap() {
            Command::ReadCompatibility { person_a, person_b } => {
                assert_eq!(person_a, None);
                assert_eq!(person_b, "Ana");
            }
            c => panic!("{c:?}"),
        }
        match parse_intent_string(r#"Compatibility("Ana", "Ben")"#).unwrap() {
            Command::ReadCompatibility { person_a, person_b } => {
                assert_eq!(person_a.as_deref(), Some("Ana"));
                assert_eq!(person_b, "Ben");
            }
            c => panic!("{c:?}"),
        }
        assert!(matches!(
            parse_intent_string(r#"AddPerson("born 3 March 1991 in Lagos", "Ana")"#).unwrap(),
            Command::AddPersonFromText { is_self: false, .. }
        ));
        assert!(matches!(
            parse_intent_string(r#"SaveMoment("Our first date")"#).unwrap(),
            Command::SaveMoment { name: Some(_), jd_ut: None, place: None }
        ));
    }

    #[test]
    fn harmony_scores_above_tension() {
        use crate::sparse::{CrossAspect, compute_chart_comparison};
        let q = |m: u32| SparseChartQuery {
            year: 1990,
            month: Some(m),
            day: Some(1),
            time_type: "EXACT".into(),
            time_str: Some("12:00".into()),
            location_name: None,
            lat: Some(0.0),
            lon: Some(0.0),
            timezone: Some("UTC".into()),
            hsys: "P".into(),
            sidereal_ayanamsa: None,
            body_ids: vec![],
            sidereal_config: None,
        };
        let mut cmp = compute_chart_comparison(&q(1), &q(5));
        let mk = |kind: &str| CrossAspect {
            body_a: "Venus".into(),
            body_b: "Mars".into(),
            aspect_name: kind.into(),
            exact_angle: 0.0,
            orb_deg: 0.5,
            certain: true,
        };
        cmp.cross_aspects = vec![mk("Trine"), mk("Sextile")];
        let good = read_compatibility(&cmp, "You", "Ana");
        cmp.cross_aspects = vec![mk("Square"), mk("Square")];
        let hard = read_compatibility(&cmp, "You", "Ana");
        assert!(good.score > hard.score, "{} vs {}", good.score, hard.score);
        assert!(good.strengths[0].contains("chemistry"), "{:?}", good.strengths);
        assert!(hard.challenges[0].starts_with("Your Venus challenges Ana's Mars"), "{:?}", hard.challenges);
    }
}
