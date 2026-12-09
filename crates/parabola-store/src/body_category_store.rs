//! The user's own body categories, stored in the vault. The categories
//! themselves (types, built-in families) live in `body_categories`.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

use crate::body_categories::{
    BUILTIN, BodyCategory, CategoryEdit, CategoryMode, MAX_CUSTOM, MAX_MEMBERS, MAX_NAME,
    is_known_body, push_unique, slug,
};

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
            body_ids: universe
                .iter()
                .copied()
                .filter(|&id| crate::points::category(id) == key)
                .collect(),
        })
        .filter(|c| !c.body_ids.is_empty())
        .collect();
    out.extend(custom);
    out
}

pub fn save_in_root(root: &Path, edit: CategoryEdit) -> Result<BodyCategory, String> {
    let mut store = load(root);
    let idx = match edit.id.as_deref() {
        Some(id) if BUILTIN.iter().any(|b| b.0 == id) => {
            return Err(format!(
                "'{id}' is a built-in category; make a custom one instead"
            ));
        }
        Some(id) => store
            .categories
            .iter()
            .position(|c| c.id == id)
            .ok_or_else(|| format!("No custom category '{id}'"))?,
        None => {
            let name = edit
                .name
                .as_deref()
                .map(str::trim)
                .filter(|n| !n.is_empty());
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
            store.categories.push(BodyCategory {
                id,
                name: String::new(),
                custom: true,
                body_ids: vec![],
            });
            store.categories.len() - 1
        }
    };
    let cat = &mut store.categories[idx];
    if let Some(name) = edit
        .name
        .as_deref()
        .map(str::trim)
        .filter(|n| !n.is_empty())
    {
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
pub fn apply_in_root(
    root: &Path,
    id: &str,
    mode: CategoryMode,
    selection: &[i32],
) -> Result<Vec<i32>, String> {
    let cats = list_in_root(root, selection);
    let members = &cats
        .iter()
        .find(|c| c.id == id || c.name.eq_ignore_ascii_case(id))
        .ok_or_else(|| format!("No body category '{id}'"))?
        .body_ids;
    let mode = match mode {
        CategoryMode::Toggle if members.iter().all(|m| selection.contains(m)) => {
            CategoryMode::Remove
        }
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
    use crate::body_categories::{CategoryEdit, CategoryMode};
    use crate::points::{ASC_ID, MC_ID};

    #[test]
    fn categories_sort_isolate_and_readd() {
        let root = std::env::temp_dir().join(format!("parabola_bodycat_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let sun_moon = crate::midpoints::midpoint_id(0, 1).unwrap();

        let cats = list_in_root(&root, &[sun_moon]);
        let angles = cats.iter().find(|c| c.id == "angle").unwrap();
        assert!(angles.body_ids.contains(&ASC_ID) && !angles.body_ids.contains(&0));
        assert_eq!(
            cats.iter().find(|c| c.id == "midpoint").unwrap().body_ids,
            vec![sun_moon]
        );

        // Sort bodies of any kind, a midpoint included, into a custom category.
        let c = save_in_root(
            &root,
            CategoryEdit {
                name: Some("Lights & Angles".into()),
                add: vec![0, 1, ASC_ID, sun_moon],
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(c.id, "custom:lights-angles");
        let c = save_in_root(
            &root,
            CategoryEdit {
                id: Some(c.id),
                remove: vec![1],
                add: vec![0, MC_ID],
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(c.body_ids, vec![0, ASC_ID, sun_moon, MC_ID]);
        assert!(
            save_in_root(
                &root,
                CategoryEdit {
                    id: Some("planet".into()),
                    ..Default::default()
                }
            )
            .is_err()
        );
        assert!(
            save_in_root(
                &root,
                CategoryEdit {
                    id: Some(c.id.clone()),
                    add: vec![-77],
                    ..Default::default()
                }
            )
            .is_err()
        );

        // Exclusive view drops everything else; bodies come back by category or one by one.
        let sel = vec![0, 1, 2, 4];
        let only = apply_in_root(&root, &c.id, CategoryMode::Only, &sel).unwrap();
        assert_eq!(only, c.body_ids);
        let back = apply_in_root(&root, "planet", CategoryMode::Add, &only).unwrap();
        assert!(back.contains(&1) && back.contains(&4) && back.contains(&ASC_ID));
        assert_eq!(
            apply_in_root(&root, "Angles", CategoryMode::Remove, &back)
                .unwrap()
                .contains(&ASC_ID),
            false
        );
        let toggled = apply_in_root(&root, "angle", CategoryMode::Toggle, &[0]).unwrap();
        assert!(toggled.contains(&MC_ID));
        assert_eq!(
            apply_in_root(&root, "angle", CategoryMode::Toggle, &toggled).unwrap(),
            vec![0]
        );

        delete_in_root(&root, &c.id).unwrap();
        assert!(list_in_root(&root, &[]).iter().all(|c| !c.custom));
        let _ = std::fs::remove_dir_all(&root);
    }
}
