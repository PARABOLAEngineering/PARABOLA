//! Embedded offline translations for PARABOLA Knowledgebase articles,
//! tradition lenses, categories, and zodiac/lunar entries across all 14 languages.
//!
//! Uses `include_str!` + `OnceLock` with existing `serde_json` (zero extra crates,
//! 100% deterministic offline operation).

use std::collections::HashMap;
use std::sync::OnceLock;

use serde::Deserialize;

use crate::knowledge::{
    KnowledgeArticle, TraditionLensInfo, get_knowledge_article, list_knowledge_articles_filtered,
};
use crate::ui_theme::normalize_language_code;

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct KbLensTrans {
    label: String,
    description: String,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct KbArticleTrans {
    title: String,
    subtitle: String,
    astronomy: String,
    astrology: String,
    preparation_notes: String,
    keywords: Vec<String>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct KbSignTrans {
    name: String,
    overview: String,
    astronomy_note: String,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct KbHouseTrans {
    title: String,
    overview: String,
    diurnal_zone: String,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct KbNakshatraTrans {
    name: String,
    deity: String,
    shakti: String,
    interpretation: String,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
struct KbZodiacTrans {
    signs: HashMap<String, KbSignTrans>,
    houses: HashMap<String, KbHouseTrans>,
    nakshatras: HashMap<String, KbNakshatraTrans>,
    planets: HashMap<String, String>,
    templates: HashMap<String, String>,
}

#[derive(Debug, Clone, Deserialize, Default)]
#[serde(default)]
struct KbPack {
    categories: HashMap<String, String>,
    lenses: HashMap<String, KbLensTrans>,
    articles: HashMap<String, KbArticleTrans>,
    /// Localized expansion notes (disambiguation + in-depth + ambiguities) keyed
    /// by the article slug. `sources` stay in the original language.
    expansions: HashMap<String, crate::knowledge_model::KbExpansion>,
    zodiac: KbZodiacTrans,
}

static KB_PACKS: OnceLock<HashMap<&'static str, OnceLock<Option<KbPack>>>> = OnceLock::new();

/// The raw source of each localized pack. Parsing is deferred per language:
/// a visitor only pays for the pack they actually read, not every pack the
/// binary can ship. `include_str!` keeps the JSON in read-only data, so even
/// the unparsed packs cost nothing on the heap.
const PACK_SOURCES: &[(&str, &str)] = &[
    (
        "es",
        include_str!("../../../flutter_ui/assets/l10n/kb_es.json"),
    ),
    (
        "fr",
        include_str!("../../../flutter_ui/assets/l10n/kb_fr.json"),
    ),
    (
        "ja",
        include_str!("../../../flutter_ui/assets/l10n/kb_ja.json"),
    ),
    (
        "el",
        include_str!("../../../flutter_ui/assets/l10n/kb_el.json"),
    ),
    (
        "ru",
        include_str!("../../../flutter_ui/assets/l10n/kb_ru.json"),
    ),
    (
        "ar",
        include_str!("../../../flutter_ui/assets/l10n/kb_ar.json"),
    ),
    (
        "pt_BR",
        include_str!("../../../flutter_ui/assets/l10n/kb_pt_BR.json"),
    ),
    (
        "hi",
        include_str!("../../../flutter_ui/assets/l10n/kb_hi.json"),
    ),
    (
        "bn",
        include_str!("../../../flutter_ui/assets/l10n/kb_bn.json"),
    ),
    (
        "mr",
        include_str!("../../../flutter_ui/assets/l10n/kb_mr.json"),
    ),
    (
        "ta",
        include_str!("../../../flutter_ui/assets/l10n/kb_ta.json"),
    ),
    (
        "zh_Hans",
        include_str!("../../../flutter_ui/assets/l10n/kb_zh_Hans.json"),
    ),
    (
        "zh_Hant",
        include_str!("../../../flutter_ui/assets/l10n/kb_zh_Hant.json"),
    ),
    (
        "ko",
        include_str!("../../../flutter_ui/assets/l10n/kb_ko.json"),
    ),
];

/// Returns the parsed pack for `code`, parsing it on first use and caching it.
fn kb_pack(code: &str) -> Option<&'static KbPack> {
    let slots = KB_PACKS.get_or_init(|| {
        PACK_SOURCES
            .iter()
            .map(|(code, _)| (*code, OnceLock::new()))
            .collect()
    });
    let raw = PACK_SOURCES.iter().find(|(c, _)| *c == code)?.1;
    slots
        .get(code)?
        .get_or_init(|| serde_json::from_str::<KbPack>(raw).ok())
        .as_ref()
}

/// Resolves an explicit language override or falls back to the Investigator Profile language.
pub fn resolve_effective_kb_lang(explicit_lang: Option<&str>) -> String {
    if let Some(raw) = explicit_lang {
        let trimmed = raw.trim();
        if !trimmed.is_empty() {
            return normalize_language_code(trimmed);
        }
    }
    normalize_language_code(
        crate::ui_theme::get_ui_preferences()
            .investigator_profile
            .effective_language(),
    )
}

/// Translates a `TraditionLensInfo` in place when a non-English language pack exists.
pub fn localize_tradition_lens(lens: &mut TraditionLensInfo, lang: &str) {
    let norm = normalize_language_code(lang);
    if norm == "en" {
        return;
    }
    let Some(pack) = kb_pack(norm.as_str()) else {
        return;
    };
    if let Some(tr) = pack.lenses.get(&lens.id) {
        if !tr.label.trim().is_empty() {
            lens.label = tr.label.clone();
        }
        if !tr.description.trim().is_empty() {
            lens.description = tr.description.clone();
        }
    }
}

/// Translates a `KnowledgeArticle` in place when a non-English language pack exists.
pub fn localize_knowledge_article(article: &mut KnowledgeArticle, lang: &str) {
    if article.is_user_contributed {
        return;
    }
    let norm = normalize_language_code(lang);
    if norm == "en" {
        return;
    }
    let Some(pack) = kb_pack(norm.as_str()) else {
        return;
    };

    if let Some(expansion) = article.expansion.as_mut()
        && let Some(tr) = pack.expansions.get(&article.slug)
    {
        apply_expansion_translation(expansion, tr);
    }

    if let Some(tr) = pack.articles.get(&article.slug) {
        if !tr.title.trim().is_empty() {
            article.title = tr.title.clone();
        }
        if !tr.subtitle.trim().is_empty() {
            article.subtitle = tr.subtitle.clone();
        }
        if !tr.astronomy.trim().is_empty() {
            article.astronomy = tr.astronomy.clone();
        }
        if !tr.astrology.trim().is_empty() {
            article.astrology = tr.astrology.clone();
        }
        if !tr.preparation_notes.trim().is_empty() {
            article.preparation_notes = tr.preparation_notes.clone();
        }
        if !tr.keywords.is_empty() {
            article.keywords = tr.keywords.clone();
        }
        return;
    }

    if article.slug.starts_with("kb://signs/")
        && let Some(tr) = pack.zodiac.signs.get(&article.slug)
    {
        if !tr.name.trim().is_empty() {
            article.title = if article.symbol.trim().is_empty() {
                tr.name.clone()
            } else {
                format!("{} {}", article.symbol.trim(), tr.name.trim())
            };
        }
        if !tr.overview.trim().is_empty() {
            article.astrology = tr.overview.clone();
        }
        if !tr.astronomy_note.trim().is_empty() {
            article.astronomy = tr.astronomy_note.clone();
        }
        return;
    }

    if article.slug.starts_with("kb://houses/")
        && let Some(tr) = pack.zodiac.houses.get(&article.slug)
    {
        if !tr.title.trim().is_empty() {
            article.title = tr.title.clone();
        }
        if !tr.overview.trim().is_empty() {
            article.astrology = tr.overview.clone();
        }
        if !tr.diurnal_zone.trim().is_empty() {
            article.astronomy = tr.diurnal_zone.clone();
        }
        return;
    }

    if article.slug.starts_with("kb://nakshatras/")
        && let Some(tr) = pack.zodiac.nakshatras.get(&article.slug)
    {
        if !tr.name.trim().is_empty() {
            article.title = tr.name.clone();
        }
        if !tr.deity.trim().is_empty() && !tr.shakti.trim().is_empty() {
            article.subtitle = format!("{} • {}", tr.deity.trim(), tr.shakti.trim());
        }
        if !tr.interpretation.trim().is_empty() {
            article.astrology = tr.interpretation.clone();
        }
    }
}

fn apply_expansion_translation(
    expansion: &mut crate::knowledge_model::KbExpansion,
    tr: &crate::knowledge_model::KbExpansion,
) {
    if !tr.disambiguation.trim().is_empty() {
        expansion.disambiguation = tr.disambiguation.clone();
    }
    if !tr.in_depth.trim().is_empty() {
        expansion.in_depth = tr.in_depth.clone();
    }
    for (dst, src) in expansion.ambiguities.iter_mut().zip(tr.ambiguities.iter()) {
        if !src.term.trim().is_empty() {
            dst.term = src.term.clone();
        }
        for (dst_m, src_m) in dst.meanings.iter_mut().zip(src.meanings.iter()) {
            if !src_m.tradition_or_author.trim().is_empty() {
                dst_m.tradition_or_author = src_m.tradition_or_author.clone();
            }
            if !src_m.meaning.trim().is_empty() {
                dst_m.meaning = src_m.meaning.clone();
            }
        }
    }
}

/// Lists Knowledgebase articles filtered by category/lenses/tag and Unicode search
/// in the resolved language.
pub fn list_knowledge_articles_filtered_localized(
    category: Option<&str>,
    search: Option<&str>,
    lenses: Option<&[String]>,
    tag: Option<&str>,
    include_user: bool,
    lang: Option<&str>,
) -> Vec<KnowledgeArticle> {
    let eff_lang = resolve_effective_kb_lang(lang);
    if eff_lang == "en" {
        return list_knowledge_articles_filtered(category, search, lenses, tag, include_user);
    }

    let query = search
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty());

    let articles = list_knowledge_articles_filtered(category, None, lenses, tag, include_user);
    let mut out = Vec::with_capacity(articles.len());
    for mut art in articles {
        let orig_hay = if query.is_some() {
            Some(
                format!(
                    "{} {} {} {}",
                    art.slug,
                    art.title,
                    art.keywords.join(" "),
                    art.user_tags.join(" "),
                )
                .to_lowercase(),
            )
        } else {
            None
        };
        localize_knowledge_article(&mut art, &eff_lang);
        if let Some(ref q) = query {
            let loc_hay = format!(
                "{} {} {} {} {} {} {}",
                art.slug,
                art.title,
                art.subtitle,
                art.astronomy,
                art.astrology,
                art.keywords.join(" "),
                art.user_tags.join(" "),
            )
            .to_lowercase();
            let orig_match = orig_hay.as_deref().is_some_and(|h| h.contains(q));
            if !loc_hay.contains(q) && !orig_match {
                continue;
            }
        }
        out.push(art);
    }
    out
}

/// Resolves and localizes a single Knowledgebase article by slug or deep-link URI.
pub fn get_knowledge_article_localized(
    slug_or_uri: &str,
    lang: Option<&str>,
) -> Option<KnowledgeArticle> {
    let mut art = get_knowledge_article(slug_or_uri)?;
    let eff_lang = resolve_effective_kb_lang(lang);
    localize_knowledge_article(&mut art, &eff_lang);
    Some(art)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ui_theme::SUPPORTED_LANGUAGE_CODES;

    #[test]
    fn every_language_pack_translates_the_same_articles() {
        // Tamil once shipped 64 of 82; a reader then got English mid-browse.
        let reference: std::collections::BTreeSet<_> =
            kb_pack("hi").unwrap().articles.keys().collect();
        for code in PACK_SOURCES.iter().map(|(code, _)| *code) {
            let pack = kb_pack(code).expect("pack parses");
            let have: std::collections::BTreeSet<_> = pack.articles.keys().collect();
            let missing: Vec<_> = reference.difference(&have).collect();
            assert!(missing.is_empty(), "{code} lacks {missing:?}");
        }
    }

    #[test]
    fn all_non_english_kb_packs_load_and_localize_master_of_nativity() {
        assert_eq!(PACK_SOURCES.len(), 14);

        for code in SUPPORTED_LANGUAGE_CODES.iter().copied() {
            let art = get_knowledge_article_localized(
                "kb://traditions/master-of-the-nativity",
                Some(code),
            )
            .expect("master-of-the-nativity exists");
            assert!(!art.title.trim().is_empty(), "empty title for {code}");
            assert!(
                !art.astrology.trim().is_empty(),
                "empty astrology for {code}"
            );
            if code != "en" {
                let en_art =
                    get_knowledge_article("kb://traditions/master-of-the-nativity").unwrap();
                assert_ne!(art.title, en_art.title, "untranslated title for {code}");
                assert_ne!(
                    art.astrology, en_art.astrology,
                    "untranslated body for {code}"
                );
            }
        }
    }

    #[test]
    fn marathi_distinct_from_hindi_and_chinese_scripts_distinct() {
        let hi =
            get_knowledge_article_localized("kb://traditions/master-of-the-nativity", Some("hi"))
                .unwrap();
        let mr =
            get_knowledge_article_localized("kb://traditions/master-of-the-nativity", Some("mr"))
                .unwrap();
        assert_ne!(hi.astronomy, mr.astronomy);
        assert_ne!(hi.astrology, mr.astrology);

        let hans = get_knowledge_article_localized(
            "kb://traditions/master-of-the-nativity",
            Some("zh_Hans"),
        )
        .unwrap();
        let hant = get_knowledge_article_localized(
            "kb://traditions/master-of-the-nativity",
            Some("zh_Hant"),
        )
        .unwrap();
        assert_ne!(hans.title, hant.title);
        assert_ne!(hans.astrology, hant.astrology);
    }

    #[test]
    fn localized_search_finds_entries_in_native_script_and_english_slug() {
        let ja_hits = list_knowledge_articles_filtered_localized(
            None,
            Some("ネイタル"),
            None,
            None,
            true,
            Some("ja"),
        );
        assert!(
            ja_hits
                .iter()
                .any(|a| a.slug == "kb://traditions/master-of-the-nativity"),
            "Expected Japanese search hit for Master of the Nativity"
        );
    }

    #[test]
    fn every_expansion_is_translated_in_every_pack() {
        // Expansions are the deep reading layer: disambiguation, in-depth notes
        // and tradition meanings. A half-translated pack would drop a reader
        // back into English mid-article, so every pack must cover every slug.
        let expansions = crate::knowledge::kb_expansions();
        for code in PACK_SOURCES.iter().map(|(code, _)| *code) {
            let pack = kb_pack(code).expect("pack parses");
            let missing: Vec<_> = expansions
                .keys()
                .filter(|slug| !pack.expansions.contains_key(slug.as_str()))
                .collect();
            assert!(
                missing.is_empty(),
                "{code} lacks localized expansions for {} slug(s), e.g. {:?}",
                missing.len(),
                &missing[..missing.len().min(5)]
            );
            for (slug, tr) in &pack.expansions {
                assert!(
                    !tr.disambiguation.trim().is_empty() || !tr.in_depth.trim().is_empty(),
                    "{code} has an empty expansion for {slug}"
                );
            }
        }
    }

    #[test]
    fn localized_expansion_replaces_english_on_a_dynamic_decan() {
        let en = get_knowledge_article("kb://decans/aries-1").unwrap();
        let en_exp = en.expansion.expect("English decan expansion");
        for code in SUPPORTED_LANGUAGE_CODES.iter().copied() {
            if code == "en" {
                continue;
            }
            let art = get_knowledge_article_localized("kb://decans/aries-1", Some(code))
                .expect("localized decan");
            let exp = art.expansion.expect("localized decan keeps expansion");
            assert_ne!(
                exp.disambiguation, en_exp.disambiguation,
                "{code} left the decan disambiguation in English"
            );
            assert_ne!(
                exp.in_depth, en_exp.in_depth,
                "{code} left in-depth in English"
            );
            assert_eq!(
                exp.sources.len(),
                en_exp.sources.len(),
                "{code} changed the citation list length"
            );
        }
    }
}

/// `PARABOLA_KB_EN_OUT=path cargo test --lib dump_english_kb_pack -- --ignored`
/// writes the English source in the same shape as `kb_<lang>.json`, for translators.
#[cfg(test)]
mod english_source {
    use serde_json::{Map, Value, json};

    #[test]
    #[ignore]
    fn dump_english_kb_pack() {
        let Ok(out) = std::env::var("PARABOLA_KB_EN_OUT") else {
            return;
        };
        let hi: Value =
            serde_json::from_str(include_str!("../../../flutter_ui/assets/l10n/kb_hi.json"))
                .unwrap();
        let art = |slug: &str| {
            crate::knowledge::get_knowledge_article(slug).unwrap_or_else(|| panic!("{slug}"))
        };
        let keys = |v: &Value| v.as_object().unwrap().keys().cloned().collect::<Vec<_>>();
        let mut articles = Map::new();
        for slug in keys(&hi["articles"]) {
            let a = art(&slug);
            articles.insert(slug, json!({"title": a.title, "subtitle": a.subtitle, "astronomy": a.astronomy,
                "astrology": a.astrology, "preparationNotes": a.preparation_notes, "keywords": a.keywords}));
        }
        let z = &hi["zodiac"];
        let mut signs = Map::new();
        for slug in keys(&z["signs"]) {
            let a = art(&slug);
            signs.insert(
                slug,
                json!({"name": a.title, "overview": a.astrology, "astronomyNote": a.astronomy}),
            );
        }
        let mut houses = Map::new();
        for slug in keys(&z["houses"]) {
            let a = art(&slug);
            houses.insert(
                slug,
                json!({"title": a.title, "overview": a.astrology, "diurnalZone": a.astronomy}),
            );
        }
        let mut naks = Map::new();
        for slug in keys(&z["nakshatras"]) {
            let a = art(&slug);
            let (deity, shakti) = a
                .subtitle
                .split_once(" • ")
                .unwrap_or((a.subtitle.as_str(), ""));
            naks.insert(slug, json!({"name": a.title, "deity": deity, "shakti": shakti, "interpretation": a.astrology}));
        }
        let lenses: Map<String, Value> = crate::knowledge::list_tradition_lenses()
            .into_iter()
            .map(|l| {
                (
                    l.id,
                    json!({"label": l.label, "description": l.description}),
                )
            })
            .collect();
        let pack = json!({
            "categories": hi["categories"].as_object().unwrap().keys().map(|k| (k.clone(), json!(k))).collect::<Map<_, _>>(),
            "lenses": lenses,
            "articles": articles,
            "zodiac": {"signs": signs, "houses": houses, "nakshatras": naks,
                "planets": z["planets"].as_object().unwrap().keys().map(|k| (k.clone(), json!(k))).collect::<Map<_, _>>(),
                "templates": z["templates"]},
            "_note": "categories/planets values are their English keys; templates show the Hindi wording with {placeholders} to keep",
        });
        std::fs::write(out, serde_json::to_string_pretty(&pack).unwrap()).unwrap();
    }
}
