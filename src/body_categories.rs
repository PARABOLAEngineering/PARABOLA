//! Body categories: the built-in families (planets, angles, lots, …) and the
//! user's own, for showing, hiding or isolating groups of bodies in any body
//! selection. Selections stay plain ID lists, so isolating a category is
//! loose: any body or category can be added back afterwards.

use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
pub struct BodyCategory {
    /// A family key ("planet", "angle", …) or "custom:<slug>".
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub custom: bool,
    #[serde(default)]
    pub body_ids: Vec<i32>,
}

/// How a category changes a selection.
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq, Eq, Default)]
#[serde(rename_all = "snake_case")]
pub enum CategoryMode {
    /// Exclusive view: the selection becomes the category's bodies.
    Only,
    #[default]
    Add,
    Remove,
    /// Remove if every member is selected, otherwise add.
    Toggle,
}

impl CategoryMode {
    pub fn parse(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "only" | "solo" | "exclusive" | "isolate" => Ok(Self::Only),
            "add" | "show" | "on" => Ok(Self::Add),
            "remove" | "hide" | "off" => Ok(Self::Remove),
            "toggle" => Ok(Self::Toggle),
            other => Err(format!("Unknown category mode '{other}' (only, add, remove, toggle)")),
        }
    }
}

pub(crate) const BUILTIN: &[(&str, &str)] = &[
    ("planet", "Planets"),
    ("node", "Nodes"),
    ("angle", "Angles"),
    ("lot", "Lots"),
    ("asteroid", "Asteroids"),
    ("uranian", "Uranian"),
    ("point", "Other points"),
    ("midpoint", "Midpoints"),
];
pub(crate) const MAX_CUSTOM: usize = 64;
pub(crate) const MAX_MEMBERS: usize = 256;
pub(crate) const MAX_NAME: usize = 48;

/// True for any ID the app can name: catalog bodies, asteroids, virtual points.
pub fn is_known_body(id: i32) -> bool {
    id >= laminar_one::bindings::SE_AST_OFFSET as i32 || crate::bodies::body_name(id) != format!("Body{id}")
}

pub(crate) fn push_unique(v: &mut Vec<i32>, id: i32) {
    if !v.contains(&id) {
        v.push(id);
    }
}

/// What to change in a custom category; `None`/empty fields keep the current value.
#[derive(Serialize, Deserialize, Clone, Debug, Default, PartialEq)]
pub struct CategoryEdit {
    /// Existing custom category to edit; omit to create one (needs `name`).
    #[serde(default)]
    pub id: Option<String>,
    #[serde(default)]
    pub name: Option<String>,
    /// Replaces the members.
    #[serde(default)]
    pub body_ids: Option<Vec<i32>>,
    /// Sorted into the category.
    #[serde(default)]
    pub add: Vec<i32>,
    /// Sorted out of it.
    #[serde(default)]
    pub remove: Vec<i32>,
}

pub(crate) fn slug(name: &str) -> String {
    let s: String = name
        .to_ascii_lowercase()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect();
    let s = s.split('-').filter(|p| !p.is_empty()).collect::<Vec<_>>().join("-");
    if s.is_empty() { "category".into() } else { s }
}
