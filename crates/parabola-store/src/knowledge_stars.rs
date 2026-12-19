//! One knowledgebase article per catalogue fixed star (`kb://stars/<catalogue id>`).
//!
//! The deep lore (disambiguation, in-depth notes, planet and angle contacts, magic,
//! nakshatra and lunar mansion) comes from `assets/knowledge/kb_stars.json`, loaded by
//! `parabola_astro::star_lore`. A star without an entry still gets an article built
//! from the catalogue, with its one-line brief.

use crate::knowledge_model::{
    KbAmbiguity, KbExpansion, KbMeaning, KnowledgeArticle, ScienceFact,
};
use parabola_astro::fixed_stars::{FixedStarCatalogEntry, list_fixed_stars_catalog};
use parabola_astro::star_lore::star_lore;
use parabola_astro::vedic::nakshatras::NAKSHATRA_METAS;
use std::sync::OnceLock;

const PREFIX: &str = "kb://stars/";
const GENERIC: &str = "kb://astronomy/fixed-stars-and-proper-motion";

/// Junction stars (yogataras), one per nakshatra, after Burgess' Surya-Siddhanta and curated
/// by hand. Bharani is 41 Arietis, which he prefers to 35; Vishakha is the bright α Librae of
/// his original pair, since the text's own position fits only the faint ι Librae. Abhijit
/// (alf_lyr) has no article here: the codebase's 27 nakshatras do not include it. The lore's
/// own `nakshatra` field is never used to link, since it mixes "junction star of" with "lies in".
const YOGATARAS: &[(usize, &[&str])] = &[
    (0, &["bet_ari"]),
    (1, &["41_ari"]),
    (2, &["eta_tau"]),
    (3, &["alf_tau"]),
    (4, &["lam_ori"]),
    (5, &["alf_ori"]),
    (6, &["bet_gem"]),
    (7, &["del_cnc"]),
    (8, &["eps_hya"]),
    (9, &["alf_leo"]),
    (10, &["del_leo"]),
    (11, &["bet_leo"]),
    (12, &["del_crv"]),
    (13, &["alf_vir"]),
    (14, &["alf_boo"]),
    (15, &["alf_lib"]),
    (16, &["del_sco"]),
    (17, &["alf_sco"]),
    (18, &["lam_sco"]),
    (19, &["del_sgr"]),
    (20, &["sig_sgr"]),
    (21, &["alf_aql"]),
    (22, &["bet_del"]),
    (23, &["lam_aqr"]),
    (24, &["alf_peg"]),
    (25, &["gam_peg"]),
    (26, &["zet_psc"]),
];

fn catalog() -> &'static [FixedStarCatalogEntry] {
    static C: OnceLock<Vec<FixedStarCatalogEntry>> = OnceLock::new();
    C.get_or_init(|| {
        let mut v = list_fixed_stars_catalog(None);
        // Royal, then Behenian, then the rest (stable within each group).
        v.sort_by_key(|s| if s.is_royal { 0 } else if s.is_behenian { 1 } else { 2 });
        v
    })
}

pub(crate) fn is_star_id(id: &str) -> bool {
    catalog().iter().any(|s| s.id == id)
}

fn nakshatra_index(id: &str) -> Option<usize> {
    YOGATARAS.iter().find(|(_, ids)| ids.contains(&id)).map(|(i, _)| *i)
}

/// Star article slugs for a nakshatra's junction stars.
pub(crate) fn stars_for_nakshatra(idx: usize) -> Vec<String> {
    catalog()
        .iter()
        .filter(|s| nakshatra_index(&s.id) == Some(idx))
        .map(|s| format!("{PREFIX}{}", s.id))
        .collect()
}

pub(crate) fn expansion_for(id: &str) -> Option<KbExpansion> {
    let l = star_lore(id)?;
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
        contacts: l.contacts.clone(),
        magic: l.magic.clone(),
        nakshatra: l.nakshatra.clone(),
        lunar_mansion: l.lunar_mansion.clone(),
        ..Default::default()
    })
}

fn build(s: &FixedStarCatalogEntry) -> KnowledgeArticle {
    let slug = format!("{PREFIX}{}", s.id);
    let lore = star_lore(&s.id);
    let class = match (s.is_royal, s.is_behenian) {
        (true, true) => "Royal Star and Behenian star",
        (true, false) => "Royal Star (Watcher)",
        (false, true) => "Behenian star",
        _ => "Fixed star",
    };
    let mut facts = vec![
        ScienceFact { label: "Magnitude".into(), value: format!("{:.2}", s.mag) },
        ScienceFact { label: "Constellation".into(), value: s.constellation.clone() },
        ScienceFact { label: "Nature".into(), value: s.nature.clone() },
        ScienceFact { label: "Class".into(), value: class.into() },
    ];
    if let Some(i) = nakshatra_index(&s.id) {
        facts.push(ScienceFact { label: "Nakshatra".into(), value: NAKSHATRA_METAS[i].name.into() });
    }
    let mut related = Vec::new();
    if let Some(i) = nakshatra_index(&s.id) {
        related.push(format!("kb://nakshatras/{}", NAKSHATRA_METAS[i].slug));
    }
    related.extend(crate::knowledge_mansions::mansion_for_star(&s.id));
    related.push(GENERIC.to_string());
    let mut keywords: Vec<String> =
        vec![s.name.clone(), s.bayer.clone(), s.constellation.clone(), "fixed star".into()];
    if let Some(l) = lore {
        keywords.extend(l.keywords.iter().cloned());
    }
    KnowledgeArticle {
        deep_link_uri: format!("parabola://v1/knowledge/stars/{}", s.id),
        category: "stars".to_string(),
        title: s.name.clone(),
        subtitle: format!("{} · {} · {}", s.bayer, s.constellation, s.nature.replace(" • ", "–")),
        symbol: "★".to_string(),
        astronomy: format!(
            "{} ({} in {}), apparent magnitude {:.2}. {}.",
            s.name, s.bayer, s.constellation, s.mag, class
        ),
        astrology: s.brief.clone(),
        preparation_notes: String::new(),
        keywords,
        related_slugs: related,
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: facts,
        sources: Vec::new(),
        traditions: vec!["astronomy".into(), "hellenistic".into(), "medieval".into(), "vedic".into()],
        user_tags: Vec::new(),
        factoids: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
        expansion: expansion_for(&s.id),
        slug,
    }
}

static ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

/// Every catalogue star, Royal and Behenian first.
pub fn articles() -> &'static [KnowledgeArticle] {
    ARTICLES.get_or_init(|| catalog().iter().map(build).collect())
}

pub fn get(slug: &str) -> Option<KnowledgeArticle> {
    articles().iter().find(|a| a.slug.eq_ignore_ascii_case(slug)).cloned()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::knowledge::{get_knowledge_article, normalize_knowledge_slug};

    #[test]
    fn every_catalogue_star_has_an_article() {
        let all = list_fixed_stars_catalog(None);
        assert_eq!(articles().len(), all.len());
        for s in &all {
            let a = get_knowledge_article(&format!("kb://stars/{}", s.id)).expect(&s.id);
            assert_eq!(a.category, "stars");
            assert_eq!(a.title, s.name);
            assert!(a.related_slugs.contains(&GENERIC.to_string()));
        }
        // Royal and Behenian first.
        assert!(articles()[0].science_facts[3].value.starts_with("Royal"));
    }

    #[test]
    fn no_category_opens_empty_on_a_new_vault() {
        let lenses = crate::ui_theme::KnowledgeLensPreferences::default().enabled_lenses;
        for c in [
            "signs", "decans", "stars", "mansions", "nakshatras", "houses", "bodies", "astronomy", "traditions",
            "sabian_symbols", "years_of_life", "transits", "aspects", "lunations", "cycles",
        ] {
            let shown = crate::knowledge::list_knowledge_articles_filtered(Some(c), None, Some(&lenses), None, false);
            assert!(!shown.is_empty(), "{c} is empty with the default lenses");
        }
    }

    #[test]
    fn old_planetarium_links_route_to_the_star() {
        assert_eq!(normalize_knowledge_slug("kb://planetarium/stars/alf_vir"), "kb://stars/alf_vir");
        assert_eq!(
            normalize_knowledge_slug("kb://planetarium/stars/nonsense"),
            GENERIC
        );
    }

    #[test]
    fn algol_carries_contacts_magic_and_sources() {
        let a = get_knowledge_article("kb://planetarium/stars/bet_per").unwrap();
        let e = a.expansion.expect("lore");
        assert!(!e.contacts.is_empty() && e.contacts.contains_key("Sun"));
        assert!(e.magic.is_some());
        assert!(!e.sources.is_empty());
    }

    #[test]
    fn spica_and_chitra_link_both_ways() {
        let star = get_knowledge_article("kb://stars/alf_vir").unwrap();
        assert!(star.related_slugs.contains(&"kb://nakshatras/chitra".to_string()));
        let nak = get_knowledge_article("kb://nakshatras/chitra").unwrap();
        assert!(nak.related_slugs.contains(&"kb://stars/alf_vir".to_string()));
    }

    #[test]
    fn yogatara_table_matches_the_nakshatra_data() {
        for (i, ids) in YOGATARAS {
            let y = NAKSHATRA_METAS[*i].yogatra;
            for id in *ids {
                let star = catalog().iter().find(|s| s.id == *id).expect(id);
                let designation = star.bayer.split(' ').next().unwrap();
                assert!(y.contains(&star.name) || y.contains(designation), "{id} not in {y}");
            }
        }
        for i in 0..NAKSHATRA_METAS.len() {
            assert_eq!(stars_for_nakshatra(i).len(), 1, "nakshatra {i}");
        }
    }
}
