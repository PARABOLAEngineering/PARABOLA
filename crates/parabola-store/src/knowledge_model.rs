//! Knowledgebase article types shared by `knowledge` and `knowledge_zodiac`.

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScienceFact {
    pub label: String,
    pub value: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TraditionFactoid {
    pub id: String,
    pub tradition: String,
    #[serde(default)]
    pub term: String,
    pub text: String,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub is_user_contributed: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub created_utc: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub updated_utc: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KnowledgeArticle {
    pub slug: String,
    pub category: String, // "bodies" | "astronomy" | "transits" | "aspects" | "lunations" | "cycles" | "traditions" | "user_notes"
    pub title: String,
    pub subtitle: String,
    pub symbol: String,
    pub astronomy: String,
    pub astrology: String,
    pub preparation_notes: String,
    pub keywords: Vec<String>,
    pub related_slugs: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub preset_query_key: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub image_asset: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nasa_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nasa_credit: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nasa_url: Option<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub science_facts: Vec<ScienceFact>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub sources: Vec<String>,
    pub deep_link_uri: String,
    #[serde(default)]
    pub traditions: Vec<String>,
    #[serde(default)]
    pub user_tags: Vec<String>,
    #[serde(default)]
    pub factoids: Vec<TraditionFactoid>,
    #[serde(default)]
    pub is_user_contributed: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub created_utc: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub updated_utc: Option<String>,
    /// Researched clarification and depth for built-in articles
    /// (assets/knowledge/kb_expansions.json).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expansion: Option<KbExpansion>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct KbExpansion {
    /// Plain paragraph separating the different senses of the term.
    #[serde(default)]
    pub disambiguation: String,
    /// Origin, calculation, reading, variants and disputes.
    #[serde(default)]
    pub in_depth: String,
    #[serde(default)]
    pub ambiguities: Vec<KbAmbiguity>,
    #[serde(default)]
    pub sources: Vec<String>,
    /// Fixed-star articles only: what the star does with each planet or angle.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub contacts: BTreeMap<String, String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub magic: Option<parabola_astro::star_lore::StarMagic>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub nakshatra: Option<parabola_astro::star_lore::StarMansion>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lunar_mansion: Option<parabola_astro::star_lore::StarMansion>,
    /// Lunar-mansion articles only: the birth reading, what the Moon here favours or
    /// warns against, and the old books' talisman.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub natal: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub favours: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub avoid: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub talisman: Option<parabola_astro::lunar_mansions::MansionTalisman>,
    /// Where the books and some modern practitioners part ways (scripts/kb_disagreements.py).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub disagreements: Vec<KbDisagreement>,
}

/// The books' position with its sources, then the practitioners' view in paraphrase.
/// Both sentences arrive fully worded; social posters are never named.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct KbDisagreement {
    pub question: String,
    pub books: String,
    #[serde(default)]
    pub sources: Vec<String>,
    pub practitioners: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct KbAmbiguity {
    pub term: String,
    pub meanings: Vec<KbMeaning>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct KbMeaning {
    pub tradition_or_author: String,
    pub meaning: String,
}

pub(crate) fn bf(tradition: &str, slug_key: &str, term: &str, text: &str) -> TraditionFactoid {
    TraditionFactoid {
        id: format!("builtin_{tradition}_{slug_key}"),
        tradition: tradition.to_string(),
        term: term.to_string(),
        text: text.to_string(),
        tags: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

#[cfg(test)]
mod disagreement_tests {
    #[test]
    fn an_expansion_can_hold_only_disagreements() {
        let e: super::KbExpansion = serde_json::from_str(
            r#"{"disambiguation":"","inDepth":"","ambiguities":[],"sources":[],"disagreements":[{"question":"q","books":"The books say: b.","sources":["s"],"practitioners":"p"}]}"#,
        )
        .unwrap();
        assert_eq!(e.disagreements[0].sources, ["s"]);
        assert!(serde_json::to_string(&e).unwrap().contains(r#""disagreements":[{"question":"q""#));
    }
}
