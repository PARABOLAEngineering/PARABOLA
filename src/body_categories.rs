//! Body categories: the built-in families (planets, angles, lots, …) and the
//! user's own, for showing, hiding or isolating groups of bodies in any body
//! selection. Selections stay plain ID lists, so isolating a category is
//! loose: any body or category can be added back afterwards.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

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

const BUILTIN: &[(&str, &str)] = &[
    ("planet", "Planets"),
    ("node", "Nodes"),
    ("angle", "Angles"),
    ("lot", "Lots"),
    ("asteroid", "Asteroids"),
    ("uranian", "Uranian"),
    ("point", "Other points"),
    ("midpoint", "Midpoints"),
];
const MAX_CUSTOM: usize = 64;
const MAX_MEMBERS: usize = 256;
const MAX_NAME: usize = 48;

#[derive(Serialize, Deserialize, Default)]
struct Store {
    #[serde(default)]
    categories: Vec<BodyCategory>,
}

fn store_path(root: &Path) -> PathBuf {
    root.join("body_categories.json")
}

fn load(root: &Path) -> Store {
    crate::vault_crypto::read_vault_file_bytes(root, &store_path(root))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

fn save(root: &Path, store: &Store) -> Result<(), String> {
    std::fs::create_dir_all(root).map_err(|e| format!("Could not create vault directory: {e}"))?;
    let json = serde_json::to_vec_pretty(store).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(root, &store_path(root), &json)
}

/// True for any ID the app can name: catalog bodies, asteroids, virtual points.
pub fn is_known_body(id: i32) -> bool {
    id >= laminar_one::bindings::SE_AST_OFFSET as i32 || crate::bodies::body_name(id) != format!("Body{id}")
}

fn push_unique(v: &mut Vec<i32>, id: i32) {
    if !v.contains(&id) {
        v.push(id);
    }
}

/// Built-in families over the catalog plus `extra` (e.g. the current
/// selection, so its midpoints and asteroids are grouped too), then the
/// user's categories. Empty families are left out.
pub fn list_in_root(root: &Path, extra: &[i32]) -> Vec<BodyCategory> {
    let custom = load(root).categories;
    let mut universe: Vec<i32> = crate::bodies::KNOWN_BODIES.iter().map(|b| b.id).collect();
    for &id in extra.iter().chain(custom.iter().flat_map(|c| &c.body_ids)) {
        push_unique(&mut universe, id);
    }
    let mut out: Vec<BodyCategory> = BUILTIN
        .iter()
        .map(|&(key, name)| BodyCategory {
            id: key.to_string(),
            name: name.to_string(),
            custom: false,
            body_ids: universe.iter().copied().filter(|&id| crate::points::category(id) == key).collect(),
        })
        .filter(|c| !c.body_ids.is_empty())
        .collect();
    out.extend(custom);
    out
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

fn slug(name: &str) -> String {
    let s: String = name
        .to_ascii_lowercase()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect();
    let s = s.split('-').filter(|p| !p.is_empty()).collect::<Vec<_>>().join("-");
    if s.is_empty() { "category".into() } else { s }
}

pub fn save_in_root(root: &Path, edit: CategoryEdit) -> Result<BodyCategory, String> {
    let mut store = load(root);
    let idx = match edit.id.as_deref() {
        Some(id) if BUILTIN.iter().any(|b| b.0 == id) => {
            return Err(format!("'{id}' is a built-in category; make a custom one instead"));
        }
        Some(id) => store
            .categories
            .iter()
            .position(|c| c.id == id)
            .ok_or_else(|| format!("No custom category '{id}'"))?,
        None => {
            let name = edit.name.as_deref().map(str::trim).filter(|n| !n.is_empty());
            let name = name.ok_or("A new category needs a name")?;
            if store.categories.len() >= MAX_CUSTOM {
                return Err(format!("At most {MAX_CUSTOM} custom categories"));
            }
            let base = format!("custom:{}", slug(name));
            let mut id = base.clone();
            let mut n = 2;
            while store.categories.iter().any(|c| c.id == id) {
                id = format!("{base}-{n}");
                n += 1;
            }
            store.categories.push(BodyCategory { id, name: String::new(), custom: true, body_ids: vec![] });
            store.categories.len() - 1
        }
    };
    let cat = &mut store.categories[idx];
    if let Some(name) = edit.name.as_deref().map(str::trim).filter(|n| !n.is_empty()) {
        cat.name = name.chars().take(MAX_NAME).collect();
    }
    if let Some(ids) = edit.body_ids {
        cat.body_ids.clear();
        cat.body_ids.extend(ids);
    }
    cat.body_ids.extend(edit.add);
    cat.body_ids.retain(|id| !edit.remove.contains(id));
    let mut seen = Vec::new();
    for &id in &cat.body_ids {
        if !is_known_body(id) {
            return Err(format!("Unknown body ID {id}"));
        }
        push_unique(&mut seen, id);
    }
    seen.truncate(MAX_MEMBERS);
    cat.body_ids = seen;
    let saved = cat.clone();
    save(root, &store)?;
    Ok(saved)
}

pub fn delete_in_root(root: &Path, id: &str) -> Result<(), String> {
    let mut store = load(root);
    let before = store.categories.len();
    store.categories.retain(|c| c.id != id);
    if store.categories.len() == before {
        return Err(format!("No custom category '{id}'"));
    }
    save(root, &store)
}

/// The selection after applying category `id` with `mode`; order is kept and
/// added bodies go at the end.
pub fn apply_in_root(root: &Path, id: &str, mode: CategoryMode, selection: &[i32]) -> Result<Vec<i32>, String> {
    let cats = list_in_root(root, selection);
    let members = &cats
        .iter()
        .find(|c| c.id == id || c.name.eq_ignore_ascii_case(id))
        .ok_or_else(|| format!("No body category '{id}'"))?
        .body_ids;
    let mode = match mode {
        CategoryMode::Toggle if members.iter().all(|m| selection.contains(m)) => CategoryMode::Remove,
        CategoryMode::Toggle => CategoryMode::Add,
        m => m,
    };
    let mut out: Vec<i32> = match mode {
        CategoryMode::Only => Vec::new(),
        _ => selection.to_vec(),
    };
    match mode {
        CategoryMode::Remove => out.retain(|id| !members.contains(id)),
        _ => members.iter().for_each(|&m| push_unique(&mut out, m)),
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::points::{ASC_ID, MC_ID};

    #[test]
    fn categories_sort_isolate_and_readd() {
        let root = std::env::temp_dir().join(format!("parabola_bodycat_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let sun_moon = crate::midpoints::midpoint_id(0, 1).unwrap();

        let cats = list_in_root(&root, &[sun_moon]);
        let angles = cats.iter().find(|c| c.id == "angle").unwrap();
        assert!(angles.body_ids.contains(&ASC_ID) && !angles.body_ids.contains(&0));
        assert_eq!(cats.iter().find(|c| c.id == "midpoint").unwrap().body_ids, vec![sun_moon]);

        // Sort bodies of any kind, a midpoint included, into a custom category.
        let c = save_in_root(&root, CategoryEdit { name: Some("Lights & Angles".into()), add: vec![0, 1, ASC_ID, sun_moon], ..Default::default() }).unwrap();
        assert_eq!(c.id, "custom:lights-angles");
        let c = save_in_root(&root, CategoryEdit { id: Some(c.id), remove: vec![1], add: vec![0, MC_ID], ..Default::default() }).unwrap();
        assert_eq!(c.body_ids, vec![0, ASC_ID, sun_moon, MC_ID]);
        assert!(save_in_root(&root, CategoryEdit { id: Some("planet".into()), ..Default::default() }).is_err());
        assert!(save_in_root(&root, CategoryEdit { id: Some(c.id.clone()), add: vec![-77], ..Default::default() }).is_err());

        // Exclusive view drops everything else; bodies come back by category or one by one.
        let sel = vec![0, 1, 2, 4];
        let only = apply_in_root(&root, &c.id, CategoryMode::Only, &sel).unwrap();
        assert_eq!(only, c.body_ids);
        let back = apply_in_root(&root, "planet", CategoryMode::Add, &only).unwrap();
        assert!(back.contains(&1) && back.contains(&4) && back.contains(&ASC_ID));
        assert_eq!(apply_in_root(&root, "Angles", CategoryMode::Remove, &back).unwrap().contains(&ASC_ID), false);
        let toggled = apply_in_root(&root, "angle", CategoryMode::Toggle, &[0]).unwrap();
        assert!(toggled.contains(&MC_ID));
        assert_eq!(apply_in_root(&root, "angle", CategoryMode::Toggle, &toggled).unwrap(), vec![0]);

        // Scripts reach all of it by name.
        use crate::intent::{parse_intent_string, Command};
        let sun_asc = crate::midpoints::midpoint_id(0, ASC_ID).unwrap();
        match parse_intent_string(r#"SaveBodyCategory("Fate", "Sun, ASC, Sun/ASC, Vertex")"#).unwrap() {
            Command::SaveBodyCategory(e) => {
                assert_eq!(e.name.as_deref(), Some("Fate"));
                assert_eq!(e.body_ids, Some(vec![0, ASC_ID, sun_asc, crate::points::VERTEX_ID]));
            }
            other => panic!("{other:?}"),
        }
        match parse_intent_string(r#"SaveBodyCategory(id="custom:fate", add="Moon", remove="Sun")"#).unwrap() {
            Command::SaveBodyCategory(e) => {
                assert_eq!((e.id.as_deref(), e.name, e.body_ids), (Some("custom:fate"), None, None));
                assert_eq!((e.add, e.remove), (vec![1], vec![0]));
            }
            other => panic!("{other:?}"),
        }
        assert_eq!(
            parse_intent_string(r#"ShowCategory("angle", "only", "Sun, Moon")"#).unwrap(),
            Command::ApplyBodyCategory { id: "angle".into(), mode: CategoryMode::Only, body_ids: vec![0, 1] }
        );
        assert!(parse_intent_string(r#"{"ApplyBodyCategory":{"id":"lot","mode":"toggle"}}"#).is_ok());

        delete_in_root(&root, &c.id).unwrap();
        assert!(list_in_root(&root, &[]).iter().all(|c| !c.custom));
        let _ = std::fs::remove_dir_all(&root);
    }
}
