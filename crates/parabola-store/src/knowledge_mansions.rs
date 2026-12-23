//! The 28 lunar mansions (`kb://mansions/<1-28>`) and their guide articles. The text comes
//! from `assets/knowledge/kb_mansions.json`, loaded by `parabola_astro::lunar_mansions`.

use crate::knowledge_model::{KbAmbiguity, KbExpansion, KbMeaning, KnowledgeArticle, ScienceFact};
use crate::knowledge_zodiac::SIGN_METAS;
use parabola_astro::lunar_mansions::{MANSION_SPAN_DEG, MANSIONS, MansionMeta, mansion_lore};
use parabola_astro::vedic::nakshatras::NAKSHATRA_METAS;
use std::sync::OnceLock;

const PREFIX: &str = "kb://mansions/";
pub(crate) const OVERVIEW: &str = "kb://mansions/overview";
/// Guide articles, in reading order: id and subtitle.
const GUIDES: &[(&str, &str)] = &[
    ("overview", "The Moon's 28 stations: what they are and how to read yours"),
    ("choosing-times", "Elections and talismans by the Moon's mansion"),
    ("letters", "The Shams al-Ma'arif and the 28 letters"),
    ("lunar-houses", "Volguine's 28 houses, counted from the birth chart"),
];

/// `8°34′ Aquarius`, for the equal boundary that starts mansion `i + 1`.
fn boundary(i: usize) -> String {
    let min = (i as f64 * MANSION_SPAN_DEG * 60.0 + 1e-6) as usize % 21_600;
    format!("{}°{:02}′ {}", min % 1800 / 60, min % 60, SIGN_METAS[min / 1800].name)
}

/// The nakshatra in the same place in the 28-fold Hindu list (Abhijit, the 22nd, has no article).
fn nakshatra_slug(number: usize) -> Option<String> {
    let i = match number {
        1..=21 => number - 1,
        22 => return None,
        _ => number - 2,
    };
    Some(format!("kb://nakshatras/{}", NAKSHATRA_METAS[i].slug))
}

/// The mansion article whose marker star this is.
pub(crate) fn mansion_for_star(star_id: &str) -> Option<String> {
    MANSIONS.iter().find(|m| m.star_id == star_id).map(|m| format!("{PREFIX}{}", m.number))
}

fn expansion_for(id: &str) -> Option<KbExpansion> {
    let l = mansion_lore(id)?;
    Some(KbExpansion {
        disambiguation: l.disambiguation.clone(),
        in_depth: l.in_depth.clone(),
        ambiguities: l
            .ambiguities
            .iter()
            .map(|a| KbAmbiguity {
                term: a.term.clone(),
                meanings: a
                    .meanings
                    .iter()
                    .map(|m| KbMeaning {
                        tradition_or_author: m.tradition_or_author.clone(),
                        meaning: m.meaning.clone(),
                    })
                    .collect(),
            })
            .collect(),
        sources: l.sources.clone(),
        natal: l.natal.clone(),
        favours: l.favours.clone(),
        avoid: l.avoid.clone(),
        talisman: l.talisman.clone(),
        disagreements: crate::knowledge::kb_expansions()
            .get(&format!("{PREFIX}{id}"))
            .map(|e| e.disagreements.clone())
            .unwrap_or_default(),
        ..Default::default()
    })
}

fn article(id: &str, title: &str, subtitle: String) -> KnowledgeArticle {
    let lore = mansion_lore(id);
    let mut keywords = vec![title.to_string(), "lunar mansion".into(), "manazil al-qamar".into()];
    keywords.extend(lore.iter().flat_map(|l| l.keywords.iter().cloned()));
    KnowledgeArticle {
        slug: format!("{PREFIX}{id}"),
        deep_link_uri: format!("parabola://v1/knowledge/mansions/{id}"),
        category: "mansions".to_string(),
        title: title.to_string(),
        subtitle,
        symbol: "☽".to_string(),
        astronomy: String::new(),
        astrology: lore.map(|l| l.summary.clone()).unwrap_or_default(),
        preparation_notes: String::new(),
        keywords,
        related_slugs: Vec::new(),
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: Vec::new(),
        sources: Vec::new(),
        traditions: vec!["astronomy".into(), "medieval".into(), "hellenistic".into(), "vedic".into()],
        user_tags: Vec::new(),
        factoids: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
        expansion: expansion_for(id),
    }
}

fn mansion(m: &MansionMeta) -> KnowledgeArticle {
    let n = m.number;
    let (from, to) = (boundary(n - 1), boundary(n));
    let fact = |label: &str, value: &str| ScienceFact { label: label.into(), value: value.into() };
    let mut related = vec![OVERVIEW.to_string(), format!("{PREFIX}choosing-times")];
    related.extend(nakshatra_slug(n));
    if crate::knowledge_stars::is_star_id(m.star_id) {
        related.push(format!("kb://stars/{}", m.star_id));
    }
    KnowledgeArticle {
        astronomy: format!(
            "Number {n} of the Moon's 28 mansions. Measured in equal parts from 0° Aries it runs from {from} \
             to {to}. Measured by the stars it begins at {} and ends where the next mansion's star begins, \
             so it drifts through the zodiac by about one degree every 72 years.",
            m.star
        ),
        related_slugs: related,
        science_facts: vec![
            fact("Mansion", &format!("{n} of 28")),
            fact("Arabic", m.arabic),
            fact("Meaning", m.meaning),
            fact("Equal division", &format!("{from} – {to}")),
            fact("Begins at the star", m.star),
        ],
        ..article(&n.to_string(), m.name, format!("Lunar mansion {n}: {}", m.meaning))
    }
}

fn guide(id: &str, subtitle: &str) -> KnowledgeArticle {
    let title = mansion_lore(id).map(|l| l.title.clone()).unwrap_or_default();
    let mut related: Vec<String> = GUIDES
        .iter()
        .filter(|(g, _)| *g != id)
        .map(|(g, _)| format!("{PREFIX}{g}"))
        .collect();
    related.push("kb://traditions/nakshatras-lunar-mansions".into());
    related.push("kb://bodies/moon".into());
    KnowledgeArticle {
        astronomy: "The Moon goes once round the stars in 27.3 days, about 13° a day, so it spends close to one \
                    day in each of 28 mansions."
            .into(),
        related_slugs: related,
        ..article(id, &title, subtitle.to_string())
    }
}

/// The guides first, then the mansions in order.
pub fn articles() -> &'static [KnowledgeArticle] {
    static ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();
    ARTICLES.get_or_init(|| {
        GUIDES.iter().map(|(id, sub)| guide(id, sub)).chain(MANSIONS.iter().map(mansion)).collect()
    })
}

pub fn get(slug: &str) -> Option<KnowledgeArticle> {
    articles().iter().find(|a| a.slug.eq_ignore_ascii_case(slug)).cloned()
}

/// The mansion table the chart draws from, with the short readings its tooltips show.
pub(crate) fn catalog() -> Vec<serde_json::Value> {
    MANSIONS
        .iter()
        .map(|m| {
            let lore = mansion_lore(&m.number.to_string());
            let mut v = serde_json::to_value(m).expect("mansion meta serializes");
            v["summary"] = lore.map(|l| l.summary.as_str()).unwrap_or_default().into();
            v["natal"] = lore.map(|l| l.natal.as_str()).unwrap_or_default().into();
            v
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::knowledge::get_knowledge_article;

    #[test]
    fn the_quarters_begin_at_the_cardinal_points() {
        assert_eq!(boundary(0), "0°00′ Aries");
        assert_eq!(boundary(1), "12°51′ Aries");
        assert_eq!(boundary(7), "0°00′ Cancer");
        assert_eq!(boundary(14), "0°00′ Libra");
        assert_eq!(boundary(21), "0°00′ Capricorn");
        assert_eq!(boundary(28), "0°00′ Aries");
    }

    #[test]
    fn every_article_is_written_and_its_links_open() {
        assert_eq!(articles().len(), 28 + GUIDES.len());
        for a in articles() {
            let got = get_knowledge_article(&a.slug).expect(&a.slug);
            assert!(!got.title.is_empty() && !got.astrology.is_empty(), "{}", a.slug);
            let e = got.expansion.expect(&a.slug);
            assert!(!e.in_depth.is_empty() && !e.sources.is_empty(), "{}", a.slug);
            for r in &got.related_slugs {
                assert!(get_knowledge_article(r).is_some(), "{} links to missing {r}", a.slug);
            }
        }
    }

    #[test]
    fn spica_and_its_mansion_link_both_ways() {
        let mansion = get_knowledge_article("kb://mansions/14").unwrap();
        assert!(mansion.related_slugs.contains(&"kb://stars/alf_vir".to_string()));
        assert!(mansion.related_slugs.contains(&"kb://nakshatras/chitra".to_string()));
        let star = get_knowledge_article("kb://stars/alf_vir").unwrap();
        assert!(star.related_slugs.contains(&"kb://mansions/14".to_string()));
    }
}
