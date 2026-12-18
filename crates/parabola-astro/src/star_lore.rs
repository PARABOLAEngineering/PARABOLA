//! Researched lore for the catalogue stars (`assets/knowledge/kb_stars.json`), keyed
//! `kb://stars/<catalogue id>`. Any subset may be present; a missing star has no lore.

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct StarMeaning {
    #[serde(default)]
    pub meaning: String,
    #[serde(default)]
    pub tradition_or_author: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct StarAmbiguity {
    #[serde(default)]
    pub term: String,
    #[serde(default)]
    pub meanings: Vec<StarMeaning>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct StarMagic {
    #[serde(default)]
    pub stone: String,
    #[serde(default)]
    pub plant: String,
    #[serde(default)]
    pub sigil: String,
    #[serde(default, rename = "use")]
    pub usage: String,
    #[serde(default)]
    pub source: String,
}

/// A nakshatra or lunar mansion the star marks.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct StarMansion {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub role: String,
    #[serde(default)]
    pub source: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct StarLore {
    #[serde(default)]
    pub disambiguation: String,
    #[serde(default)]
    pub in_depth: String,
    #[serde(default)]
    pub ambiguities: Vec<StarAmbiguity>,
    /// Keyed by "Sun" … "Saturn", "Ascendant", "Midheaven".
    #[serde(default)]
    pub contacts: BTreeMap<String, String>,
    #[serde(default)]
    pub magic: Option<StarMagic>,
    #[serde(default)]
    pub nakshatra: Option<StarMansion>,
    #[serde(default)]
    pub lunar_mansion: Option<StarMansion>,
    #[serde(default)]
    pub keywords: Vec<String>,
    #[serde(default)]
    pub sources: Vec<String>,
}

fn all() -> &'static HashMap<String, StarLore> {
    static MAP: OnceLock<HashMap<String, StarLore>> = OnceLock::new();
    MAP.get_or_init(|| {
        serde_json::from_str(include_str!("../../../assets/knowledge/kb_stars.json"))
            .expect("assets/knowledge/kb_stars.json is valid")
    })
}

/// Lore for a catalogue star id such as `bet_per`, if written.
pub fn star_lore(id: &str) -> Option<&'static StarLore> {
    all().get(&format!("kb://stars/{id}"))
}
