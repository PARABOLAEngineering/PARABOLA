//! Numerology lens (adjacent system, opt-in behind the `numerology` experiment).
//! Numbers are stored with a chart so a reading does not change under the user.
//!
//! Two traditions, kept apart the way the app keeps Western and Jyotish apart:
//! - "western": Pythagorean letters (A=1 … I=9, repeating); Life Path, birthday
//!   and name numbers keep the master numbers 11, 22 and 33 unreduced.
//! - "hindu": Chaldean letters (1–8, no letter is 9); Mulank (day of birth) and
//!   Bhagyank (whole date), always reduced to 1–9, each with a planetary ruler.
//!
//! Reduction rules (stated in `kb://traditions/numerology` and tested below):
//! - Western Life Path: month, day and year are each reduced first (keeping
//!   11/22/33), then added and reduced again (keeping 11/22/33). Summing every
//!   digit at once would hide some masters: 9 Nov 2000 is 11+9+2 = 22 here but
//!   1+1+9+2+0+0+0 = 13 → 4 digit by digit.
//! - Hindu Bhagyank: every digit of the full date added, reduced to 1–9.
//!   Mulank: the day reduced to 1–9 (29 → 11 → 2).
//! - Names: letters outside A–Z are folded (é → e, ñ → n) or ignored.

use std::sync::OnceLock;

use serde::{Deserialize, Serialize};

use crate::knowledge_model::{KnowledgeArticle, ScienceFact, TraditionFactoid};

pub const EXPERIMENT_ID: &str = "numerology";
pub const SLUG_PREFIX: &str = "kb://numerology/";
pub const ENTRANCE_SLUG: &str = "kb://traditions/numerology";

/// Numbers computed for one chart. `tradition` is "western" (Pythagorean) or
/// "hindu" (Chaldean letter values, Mulank/Bhagyank).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NumerologyProfile {
    pub tradition: String,
    /// Western Life Path, or Hindu Bhagyank (destiny number).
    pub life_path: u8,
    /// Western birthday number, or Hindu Mulank. 0 in profiles saved before it existed.
    #[serde(default)]
    pub birthday: u8,
    /// Name the user chose to compute with, if any.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name_used: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name_number: Option<u8>,
    pub computed_utc: String,
}

/// "western" or "hindu"; accepts a few synonyms.
pub fn normalize_tradition(raw: &str) -> Result<&'static str, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "western" | "pythagorean" => Ok("western"),
        "hindu" | "chaldean" | "vedic" | "jyotish" | "indian" => Ok("hindu"),
        other => Err(format!("unknown numerology tradition '{other}' (use western or hindu)")),
    }
}

fn digit_sum(mut n: u32) -> u32 {
    let mut s = 0;
    while n > 0 {
        s += n % 10;
        n /= 10;
    }
    s
}

/// Adds digits until one is left, stopping at 11, 22 or 33 when `keep_masters`.
pub fn reduce(mut n: u32, keep_masters: bool) -> u8 {
    while n > 9 && !(keep_masters && matches!(n, 11 | 22 | 33)) {
        n = digit_sum(n);
    }
    n as u8
}

/// Value of an A–Z letter: Pythagorean (western) or Chaldean (hindu).
pub fn letter_value(c: char, hindu: bool) -> Option<u8> {
    const CHALDEAN: [u8; 26] = [1, 2, 3, 4, 5, 8, 3, 5, 1, 1, 2, 3, 4, 5, 7, 8, 1, 2, 3, 4, 6, 6, 6, 5, 1, 7];
    let i = (fold_letter(c)? as u8 - b'A') as usize;
    Some(if hindu { CHALDEAN[i] } else { (i % 9) as u8 + 1 })
}

/// Upper-case A–Z for a Latin letter, accents dropped; None for anything else.
fn fold_letter(c: char) -> Option<char> {
    const FOLDS: [(&str, char); 15] = [
        ("àáâãäåāăą", 'A'), ("çćč", 'C'), ("ďđ", 'D'), ("èéêëēėęě", 'E'), ("ğ", 'G'),
        ("ìíîïīį", 'I'), ("łľ", 'L'), ("ñńň", 'N'), ("òóôõöøō", 'O'), ("ŕř", 'R'),
        ("śšş", 'S'), ("ťţ", 'T'), ("ùúûüūůű", 'U'), ("ýÿ", 'Y'), ("žźż", 'Z'),
    ];
    let lower = c.to_lowercase().next()?;
    if lower.is_ascii_lowercase() {
        return Some(lower.to_ascii_uppercase());
    }
    FOLDS.iter().find(|(set, _)| set.contains(lower)).map(|(_, l)| *l)
}

/// Total of a name's letters, reduced (masters kept in western). None if it has no Latin letters.
pub fn name_number(name: &str, hindu: bool) -> Option<u8> {
    let vals: Vec<u32> = name.chars().filter_map(|c| letter_value(c, hindu)).map(u32::from).collect();
    if vals.is_empty() {
        return None;
    }
    Some(reduce(vals.iter().sum(), !hindu))
}

/// Life Path (or Bhagyank) and birthday (or Mulank) for a full date.
pub fn date_numbers(year: i32, month: u32, day: u32, hindu: bool) -> (u8, u8) {
    let y = year.unsigned_abs();
    if hindu {
        let all = digit_sum(day) + digit_sum(month) + digit_sum(y);
        (reduce(all, false), reduce(day, false))
    } else {
        let parts = u32::from(reduce(month, true)) + u32::from(reduce(day, true)) + u32::from(reduce(y, true));
        (reduce(parts, true), reduce(day, true))
    }
}

/// Computes a profile. Needs a full date: a chart that records only a year (or a
/// year and month) has no Life Path, and this says so rather than guessing.
pub fn compute(
    year: i32,
    month: Option<u32>,
    day: Option<u32>,
    tradition: &str,
    name: Option<&str>,
) -> Result<NumerologyProfile, String> {
    let tradition = normalize_tradition(tradition)?;
    let (Some(month), Some(day)) = (month, day) else {
        return Err("Numerology needs a full birth date; this chart records only part of it.".to_string());
    };
    let valid = (1..=9999).contains(&year)
        && chrono::NaiveDate::from_ymd_opt(year, month, day).is_some();
    if !valid {
        return Err(format!("{year}-{month:02}-{day:02} is not a calendar date numerology can use"));
    }
    let hindu = tradition == "hindu";
    let (life_path, birthday) = date_numbers(year, month, day, hindu);
    let name_used = name.map(str::trim).filter(|n| !n.is_empty()).map(str::to_string);
    let name_number = match &name_used {
        Some(n) => Some(name_number(n, hindu).ok_or_else(|| {
            "That name has no Latin letters to count; numerology letter tables cover A to Z only.".to_string()
        })?),
        None => None,
    };
    Ok(NumerologyProfile {
        tradition: tradition.to_string(),
        life_path,
        birthday,
        name_used,
        name_number,
        computed_utc: chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string(),
    })
}

/// The classical planetary ruler of a Hindu number, with its knowledge-base article.
pub fn ruler(n: u8) -> Option<(&'static str, &'static str)> {
    let i = usize::from(n).checked_sub(1)?;
    HINDU.get(i).map(|h| (h.0, h.1))
}

pub fn article_slug(tradition: &str, n: u8) -> String {
    format!("{SLUG_PREFIX}{tradition}-{n}")
}

// ── Knowledge-base articles (listed only while the lens is on) ───────────────

const NOTE: &str = "Numerology is a symbolic, cultural practice, not a science or a way to predict. Read these as traditional associations and don't decide anything from a number alone.";

/// (number, keywords, short reading). Wording is PARABOLA's own summary of the
/// common modern Pythagorean meanings.
const WESTERN: [(u8, &str, &str); 12] = [
    (1, "Beginnings, independence, initiative", "One is the first number and stands for starting things: self-direction, will and the wish to go first. Its usual cautions are impatience and going it alone."),
    (2, "Partnership, tact, sensitivity", "Two is the pair: cooperation, listening and attention to other people's feelings. Its usual cautions are over-accommodating and indecision."),
    (3, "Expression, play, sociability", "Three is the number of making and sharing: speech, art, humour and company. Its usual cautions are scattering energy and staying on the surface."),
    (4, "Structure, steady work, reliability", "Four is the square: order, method, patience and building things that last. Its usual cautions are rigidity and overwork."),
    (5, "Change, freedom, curiosity", "Five sits in the middle of one to nine and is read as movement: travel, variety, the senses and adaptability. Its usual cautions are restlessness and excess."),
    (6, "Care, responsibility, home", "Six is linked with looking after people and places: family, community, fairness and beauty at home. Its usual cautions are worry and taking on too much."),
    (7, "Reflection, study, solitude", "Seven is read as the inward number: analysis, questioning, spiritual or scientific search and time alone. Its usual cautions are aloofness and suspicion."),
    (8, "Ambition, management, material matters", "Eight is associated with organising resources: work, money, authority and results. Its usual cautions are control and measuring life by achievement."),
    (9, "Completion, compassion, breadth", "Nine closes the cycle of single digits: generosity, ideals, endings and a wide view. Its usual cautions are martyrdom and difficulty letting go."),
    (11, "Master number: intuition and ideals (a heightened 2)", "Eleven is the first master number. Pythagorean books read it as a more intense Two: intuition, inspiration and idealism, with nervous strain as the cost. Some authors also give it as 11/2."),
    (22, "Master number: practical vision (a heightened 4)", "Twenty-two is read as a larger Four: the builder who turns a broad plan into something real. Books stress that the meaning is aspirational, and many people with it live it as a Four."),
    (33, "Master number: service and teaching (a heightened 6)", "Thirty-three is read as a larger Six: care given widely, through teaching or service. It is the rarest Life Path and not every author recognises it."),
];

/// (number, ruler, ruler's article, keywords, short reading). Rulers are the ones
/// modern Indian numerology uses (Cheiro's 1926 table with Rahu for 4 and Ketu for 7).
const HINDU: [(&str, &str, u8, &str, &str); 9] = [
    ("Sun", "kb://bodies/sun", 1, "Leadership, self-reliance, authority", "Number 1 belongs to the Sun (Surya): confidence, dignity and the wish to lead. Popular books warn of pride and a need to be in charge."),
    ("Moon", "kb://bodies/moon", 2, "Feeling, imagination, receptivity", "Number 2 belongs to the Moon (Chandra): sensitivity, imagination and a changeable mind. Popular books warn of moodiness and worry."),
    ("Jupiter", "kb://bodies/jupiter", 3, "Learning, counsel, principle", "Number 3 belongs to Jupiter (Guru): knowledge, teaching, ethics and good advice. Popular books warn of stubbornness and preaching."),
    ("Rahu", "kb://bodies/lunar-nodes", 4, "The unconventional, sudden turns", "Number 4 belongs to Rahu, the Moon's north node: unusual paths, ambition and going against the grain. Popular books warn of restlessness and unexpected change."),
    ("Mercury", "kb://bodies/mercury", 5, "Quick mind, trade, communication", "Number 5 belongs to Mercury (Budha): wit, business sense, speech and adaptability. Popular books warn of nervousness and haste."),
    ("Venus", "kb://bodies/venus", 6, "Harmony, beauty, comfort", "Number 6 belongs to Venus (Shukra): the arts, affection, pleasure and a pleasant home. Popular books warn of indulgence."),
    ("Ketu", "kb://bodies/lunar-nodes", 7, "Detachment, inward search", "Number 7 belongs to Ketu, the Moon's south node: intuition, spiritual interest and distance from worldly things. Popular books warn of isolation and confusion."),
    ("Saturn", "kb://bodies/saturn", 8, "Patience, duty, endurance", "Number 8 belongs to Saturn (Shani): hard work, discipline and results that come slowly. Popular books treat 8 with caution, which is a reputation rather than a fact."),
    ("Mars", "kb://bodies/mars", 9, "Energy, courage, drive", "Number 9 belongs to Mars (Mangala): courage, action and protectiveness. Popular books warn of temper and rashness."),
];

fn days_for(n: u8, keep_masters: bool) -> String {
    let days: Vec<String> = (1..=31u32).filter(|&d| reduce(d, keep_masters) == n).map(|d| d.to_string()).collect();
    days.join(", ")
}

fn build_article(tradition: &str, n: u8, title: String, subtitle: &str, how: String, reading: String, related: Vec<String>, facts: Vec<(&str, String)>) -> KnowledgeArticle {
    let slug = article_slug(tradition, n);
    let mut related_slugs = vec![ENTRANCE_SLUG.to_string()];
    related_slugs.extend(related);
    KnowledgeArticle {
        deep_link_uri: format!("parabola://v1/knowledge/{}", slug.trim_start_matches("kb://")),
        slug,
        category: "traditions".to_string(),
        title,
        subtitle: subtitle.to_string(),
        symbol: "№".to_string(),
        astronomy: how,
        astrology: reading,
        preparation_notes: NOTE.to_string(),
        keywords: vec!["numerology".to_string(), tradition.to_string(), n.to_string()],
        related_slugs,
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: facts.into_iter().map(|(l, v)| ScienceFact { label: l.to_string(), value: v }).collect(),
        sources: if tradition == "hindu" {
            vec![
                "Cheiro — Cheiro's Book of Numbers (1926)".to_string(),
                "Baldev Bhatia — Microscopy of Astrology, ch. 11 'Numerology' (ruling number by day of birth)".to_string(),
                "Prasna Marga, ch. 7 (Ashtamangala numbers), tr. B. V. Raman".to_string(),
            ]
        } else {
            vec![
                "L. Dow Balliett — The Philosophy of Numbers (1908)".to_string(),
                "Juno Jordan — Numerology: The Romance in Your Name (1965)".to_string(),
                "Robert Hand — Horoscope Symbols (1981), table of number symbolism".to_string(),
            ]
        },
        traditions: vec![EXPERIMENT_ID.to_string()],
        user_tags: Vec::new(),
        factoids: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
        expansion: None,
    }
}

fn build() -> Vec<KnowledgeArticle> {
    let mut out = Vec::new();
    for (n, kw, text) in WESTERN {
        let master = n > 9;
        let days = days_for(n, true);
        let birthday = if days.is_empty() {
            "No day of the month gives it as a birthday number.".to_string()
        } else {
            format!("As a birthday number it belongs to people born on day {days} of any month.")
        };
        let how = format!(
            "In Pythagorean numerology a Life Path of {n} comes from a birth date whose month, day and year, each reduced first, add up to {n}{}. {birthday} As a name number it is the total of the name's letters, counting A=1 to I=9 and starting again at J.",
            if master { ", which is kept as it is because it is a master number" } else { " after reduction" }
        );
        let related = if master { vec![article_slug("western", reduce(u32::from(n), false))] } else { Vec::new() };
        out.push(build_article(
            "western",
            n,
            format!("Pythagorean numerology: {n}{}", if master { " (master number)" } else { "" }),
            kw,
            how,
            text.to_string(),
            related,
            vec![("Tradition", "Western (Pythagorean)".to_string()), ("Reduces to", reduce(u32::from(n), false).to_string())],
        ));
    }
    for (planet, planet_slug, n, kw, text) in HINDU {
        let how = format!(
            "In Indian numerology the Mulank (root number) is the day of birth reduced to one digit, so {n} is the Mulank of anyone born on day {} of any month. The Bhagyank (destiny number) is every digit of the full date added and reduced, and a name number adds the name's letters with the Chaldean values, in which no letter counts 9.",
            days_for(n, false)
        );
        out.push(build_article(
            "hindu",
            n,
            format!("Indian numerology: {n} ({planet})"),
            &format!("{planet} · {kw}"),
            how,
            text.to_string(),
            vec![planet_slug.to_string()],
            vec![("Tradition", "Hindu (Chaldean letters)".to_string()), ("Ruler", planet.to_string())],
        ));
    }
    out
}

static ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

/// The hidden articles. Callers must gate on the `numerology` lens.
pub fn articles() -> &'static [KnowledgeArticle] {
    ARTICLES.get_or_init(build)
}

/// While the lens is on, planet articles say which Hindu number they rule.
pub fn factoids_for(slug: &str) -> Vec<TraditionFactoid> {
    let s = slug.to_ascii_lowercase();
    HINDU
        .iter()
        .filter(|h| h.1 == s)
        .map(|(planet, _, n, _, _)| TraditionFactoid {
            id: format!("numerology-hindu-{n}"),
            tradition: EXPERIMENT_ID.to_string(),
            term: format!("Number {n}"),
            text: format!("Indian numerology gives the number {n} to {planet} (as Mulank or Bhagyank)."),
            tags: vec!["numerology".to_string()],
            is_user_contributed: false,
            created_utc: None,
            updated_utc: None,
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reduction_keeps_masters_only_when_asked() {
        assert_eq!(reduce(29, true), 11);
        assert_eq!(reduce(29, false), 2);
        assert_eq!(reduce(1990, true), 1);
        assert_eq!(reduce(2009, true), 11);
        assert_eq!(reduce(33, true), 33);
        assert_eq!(reduce(33, false), 6);
        assert_eq!(reduce(0, true), 0);
    }

    #[test]
    fn western_life_path_reduces_parts_first() {
        // 15 May 1990: 5 + 6 + 1 = 12 → 3.
        assert_eq!(date_numbers(1990, 5, 15, false), (3, 6));
        // 29 Nov 1987: 11 + 11 + 7 = 29 → 11, and day 29 is a master birthday.
        assert_eq!(date_numbers(1987, 11, 29, false), (11, 11));
        // 9 Nov 2000: 11 + 9 + 2 = 22; digit by digit it would be 13 → 4.
        assert_eq!(date_numbers(2000, 11, 9, false), (22, 9));
        // 22 Sep 2000: 9 + 22 + 2 = 33; digit by digit 15 → 6.
        assert_eq!(date_numbers(2000, 9, 22, false), (33, 22));
    }

    #[test]
    fn hindu_numbers_sum_every_digit_and_never_keep_masters() {
        // 15-05-1990: 1+5+0+5+1+9+9+0 = 30 → 3; Mulank 15 → 6.
        assert_eq!(date_numbers(1990, 5, 15, true), (3, 6));
        // 9 Nov 2000: 9+1+1+2 = 13 → 4 (no master 22 here).
        assert_eq!(date_numbers(2000, 11, 9, true), (4, 9));
        // 29 → 11 → 2.
        assert_eq!(date_numbers(1987, 11, 29, true).1, 2);
    }

    #[test]
    fn letter_tables() {
        assert_eq!(letter_value('a', false), Some(1));
        assert_eq!(letter_value('I', false), Some(9));
        assert_eq!(letter_value('J', false), Some(1));
        assert_eq!(letter_value('Z', false), Some(8));
        assert_eq!(letter_value('F', true), Some(8));
        assert_eq!(letter_value('O', true), Some(7));
        assert!((b'A'..=b'Z').all(|c| letter_value(c as char, true) != Some(9)));
        assert_eq!(letter_value('é', false), letter_value('e', false));
        assert_eq!(letter_value('ñ', true), letter_value('n', true));
        assert_eq!(letter_value('ž', false), Some(8));
        assert_eq!(letter_value('-', false), None);
        assert_eq!(letter_value('ж', false), None);
    }

    #[test]
    fn name_numbers() {
        // ADA: 1+4+1 = 6 (Pythagorean), 1+4+1 = 6 (Chaldean).
        assert_eq!(name_number("Ada", false), Some(6));
        // JOHN: 1+6+8+5 = 20 → 2 (Pythagorean); 1+7+5+5 = 18 → 9 (Chaldean).
        assert_eq!(name_number("John", false), Some(2));
        assert_eq!(name_number("John", true), Some(9));
        // K is the 11th letter, so it counts 2 (A=1 … I=9, J=1 …).
        assert_eq!(name_number("Kk", false), Some(4));
        assert_eq!(name_number("Иван", false), None);
        assert_eq!(name_number("", true), None);
    }

    #[test]
    fn compute_refuses_partial_dates_and_bad_input() {
        assert!(compute(1990, None, None, "western", None).unwrap_err().contains("full birth date"));
        assert!(compute(1990, Some(5), None, "hindu", None).is_err());
        assert!(compute(1990, Some(2), Some(30), "western", None).is_err());
        assert!(compute(0, Some(1), Some(1), "western", None).is_err());
        assert!(compute(1990, Some(5), Some(15), "tarot", None).is_err());
        assert!(compute(1990, Some(5), Some(15), "western", Some("Иван")).is_err());
        let p = compute(1990, Some(5), Some(15), "Chaldean", Some("  John ")).unwrap();
        assert_eq!((p.tradition.as_str(), p.life_path, p.birthday, p.name_number), ("hindu", 3, 6, Some(9)));
        assert_eq!(p.name_used.as_deref(), Some("John"));
        let w = compute(1990, Some(5), Some(15), "western", Some("")).unwrap();
        assert_eq!((w.life_path, w.name_used, w.name_number), (3, None, None));
    }

    #[test]
    fn old_profiles_load_without_birthday() {
        let p: NumerologyProfile =
            serde_json::from_str(r#"{"tradition":"western","lifePath":7,"computedUtc":"2026-01-01T00:00:00Z"}"#).unwrap();
        assert_eq!((p.life_path, p.birthday, p.name_number), (7, 0, None));
    }

    #[test]
    fn articles_cover_every_number_and_link_rulers() {
        let all = articles();
        assert_eq!(all.len(), 21);
        for n in [1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 22, 33] {
            assert!(all.iter().any(|a| a.slug == article_slug("western", n)), "western {n}");
        }
        let one = all.iter().find(|a| a.slug == "kb://numerology/hindu-1").unwrap();
        assert!(one.related_slugs.contains(&"kb://bodies/sun".to_string()));
        assert!(one.astronomy.contains("1, 10, 19, 28"));
        let eleven = all.iter().find(|a| a.slug == "kb://numerology/western-11").unwrap();
        assert!(eleven.astronomy.contains("11, 29"));
        assert!(all.iter().any(|a| a.slug.ends_with("hindu-4") && a.subtitle.starts_with("Rahu · ")));
        assert_eq!(ruler(4), Some(("Rahu", "kb://bodies/lunar-nodes")));
        assert_eq!(ruler(9).unwrap().0, "Mars");
        assert_eq!(ruler(11), None);
        assert_eq!(factoids_for("kb://bodies/lunar-nodes").len(), 2);
        assert_eq!(factoids_for("kb://bodies/Saturn")[0].term, "Number 8");
        assert!(factoids_for("kb://bodies/pluto").is_empty());
    }

    #[test]
    fn chart_keeps_its_numbers_until_the_date_changes() {
        use crate::cases::{CaseChartInput, create_case_in_dir, set_chart_numerology_in_dir, upsert_case_chart_in_dir};
        let tmp = std::env::temp_dir().join(format!("numerology_chart_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        let root = tmp.join("cases");
        let input = CaseChartInput {
            label: "Ada".to_string(),
            role: "natal".to_string(),
            year: 1990,
            month: Some(5),
            day: Some(15),
            time_type: "NOON".to_string(),
            ..Default::default()
        };
        let case = create_case_in_dir(&root, "Ada", "person", "", vec![], None, Some(input.clone())).unwrap();
        let chart_id = case.charts[0].id.clone();
        // The client's numbers are ignored: the store recomputes from the chart's date.
        let mut sent = compute(2000, Some(1), Some(1), "hindu", Some("John")).unwrap();
        sent.life_path = 9;
        let c = set_chart_numerology_in_dir(&root, &case.id, &chart_id, Some(&sent)).unwrap();
        let stored = c.charts[0].numerology.clone().unwrap();
        assert_eq!((stored.life_path, stored.birthday, stored.name_number), (3, 6, Some(9)));

        let edit = CaseChartInput { id: Some(chart_id.clone()), label: "Ada L.".to_string(), ..input.clone() };
        let c = upsert_case_chart_in_dir(&root, &case.id, edit).unwrap();
        assert_eq!(c.charts[0].numerology.as_ref(), Some(&stored));

        let moved = CaseChartInput { id: Some(chart_id.clone()), day: Some(16), ..input.clone() };
        let c = upsert_case_chart_in_dir(&root, &case.id, moved).unwrap();
        assert!(c.charts[0].numerology.is_none());

        let year_only = CaseChartInput {
            id: Some(chart_id.clone()),
            month: None,
            day: None,
            ..input.clone()
        };
        upsert_case_chart_in_dir(&root, &case.id, year_only).unwrap();
        let err = set_chart_numerology_in_dir(&root, &case.id, &chart_id, Some(&sent)).unwrap_err();
        assert!(err.contains("full birth date"), "{err}");
        let c = set_chart_numerology_in_dir(&root, &case.id, &chart_id, None).unwrap();
        assert!(c.charts[0].numerology.is_none());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn lens_is_off_until_switched_on() {
        use crate::knowledge::{get_knowledge_article_in_root, list_tradition_lenses_in_root};
        let tmp = std::env::temp_dir().join(format!("numerology_lens_{}", std::process::id()));
        std::fs::create_dir_all(&tmp).unwrap();
        assert!(get_knowledge_article_in_root(&tmp, ENTRANCE_SLUG).is_some());
        assert!(get_knowledge_article_in_root(&tmp, "kb://numerology/western-7").is_none());
        assert!(!list_tradition_lenses_in_root(&tmp).iter().any(|l| l.id == EXPERIMENT_ID));

        crate::ui_theme::set_experiment_unlocked_in_root(&tmp, EXPERIMENT_ID, true).unwrap();
        assert!(get_knowledge_article_in_root(&tmp, "kb://numerology/western-7").is_some());
        let lens = list_tradition_lenses_in_root(&tmp).into_iter().find(|l| l.id == EXPERIMENT_ID).unwrap();
        assert_eq!(lens.kind, "adjacent");
        let sun = get_knowledge_article_in_root(&tmp, "kb://bodies/sun").unwrap();
        assert!(sun.factoids.iter().any(|f| f.tradition == EXPERIMENT_ID && f.term == "Number 1"));

        crate::ui_theme::set_experiment_unlocked_in_root(&tmp, EXPERIMENT_ID, false).unwrap();
        assert!(get_knowledge_article_in_root(&tmp, "kb://numerology/western-7").is_none());
        let _ = std::fs::remove_dir_all(&tmp);
    }
}
