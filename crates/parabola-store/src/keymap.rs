//! Keyboard shortcuts the user has rebound, stored in the vault.
//!
//! Only overrides are stored: action id -> bindings such as `mod+shift+s`
//! (`mod` is Cmd on Apple platforms and Ctrl elsewhere). An empty list turns
//! an action's keys off. The actions and their default keys belong to the UI.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

pub type Bindings = BTreeMap<String, Vec<String>>;

const MODIFIERS: [&str; 5] = ["mod", "ctrl", "alt", "shift", "meta"];

fn store_path(root: &Path) -> PathBuf {
    root.join("keymap.json")
}

pub fn load_in_root(root: &Path) -> Bindings {
    crate::vault_crypto::read_vault_file_bytes(root, &store_path(root))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

/// One binding in canonical form: lower case, modifiers first in a fixed
/// order, then exactly one key.
pub fn normalize_binding(raw: &str) -> Result<String, String> {
    let raw = raw.trim().to_lowercase();
    // "+" alone, or as the last key ("shift++"), is the plus key itself.
    let (head, key) = match raw.strip_suffix("++") {
        Some(h) => (h, "+".to_string()),
        None if raw == "+" => ("", "+".to_string()),
        None => match raw.rsplit_once('+') {
            Some((h, k)) => (h, k.trim().to_string()),
            None => ("", raw.clone()),
        },
    };
    if key.is_empty() {
        return Err(format!("\"{raw}\" has no key"));
    }
    if MODIFIERS.contains(&key.as_str()) {
        return Err(format!("\"{raw}\" is only a modifier"));
    }
    let mut mods: Vec<&str> = Vec::new();
    for m in head.split('+').map(str::trim).filter(|m| !m.is_empty()) {
        let m = match m {
            "cmd" | "command" | "super" | "win" => "meta",
            "control" => "ctrl",
            "option" | "opt" => "alt",
            other => other,
        };
        if !MODIFIERS.contains(&m) {
            return Err(format!("unknown modifier \"{m}\" in \"{raw}\""));
        }
        if !mods.contains(&m) {
            mods.push(m);
        }
    }
    mods.sort_by_key(|m| MODIFIERS.iter().position(|x| x == m));
    mods.push(&key);
    Ok(mods.join("+"))
}

/// Stores `bindings` (merged into the current overrides, or replacing them).
pub fn set_in_root(root: &Path, bindings: &Bindings, merge: bool) -> Result<Bindings, String> {
    let mut next = if merge {
        load_in_root(root)
    } else {
        Bindings::new()
    };
    for (action, keys) in bindings {
        let action = action.trim();
        if action.is_empty() {
            continue;
        }
        let mut clean = Vec::new();
        for k in keys {
            let k = normalize_binding(k)?;
            if !clean.contains(&k) {
                clean.push(k);
            }
        }
        next.insert(action.to_string(), clean);
    }
    std::fs::create_dir_all(root).map_err(|e| format!("Could not create vault directory: {e}"))?;
    let json = serde_json::to_vec_pretty(&next).map_err(|e| e.to_string())?;
    crate::vault_crypto::write_vault_file_bytes(root, &store_path(root), &json)?;
    Ok(next)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bindings_normalize_store_merge_and_reset() {
        assert_eq!(normalize_binding("Shift+Ctrl+S").unwrap(), "ctrl+shift+s");
        assert_eq!(
            normalize_binding(" cmd + option + arrowleft ").unwrap(),
            "alt+meta+arrowleft"
        );
        assert_eq!(normalize_binding("shift++").unwrap(), "shift++");
        assert_eq!(normalize_binding("?").unwrap(), "?");
        assert!(normalize_binding("ctrl+").is_err());
        assert!(normalize_binding("shift").is_err());
        assert!(normalize_binding("hyper+k").is_err());

        let root = std::env::temp_dir().join(format!("parabola_keymap_{}", std::process::id()));
        let mut b = Bindings::new();
        b.insert(
            "chart.wind_forward".into(),
            vec!["L".into(), "shift+arrowright".into()],
        );
        set_in_root(&root, &b, false).unwrap();
        let mut more = Bindings::new();
        more.insert("app.help".into(), vec![]);
        let merged = set_in_root(&root, &more, true).unwrap();
        assert_eq!(merged["chart.wind_forward"], vec!["l", "shift+arrowright"]);
        assert_eq!(merged["app.help"], Vec::<String>::new());
        assert_eq!(load_in_root(&root), merged);
        assert!(
            set_in_root(&root, &Bindings::new(), false)
                .unwrap()
                .is_empty()
        );
        std::fs::remove_dir_all(&root).ok();
    }
}
