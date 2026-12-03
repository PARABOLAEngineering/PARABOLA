//! Saved temporal queries in the user's vault: the vault-path wrappers
//! around `temporal`'s `*_in_dir` functions (store layer, since only the
//! store knows where the vault is).

use std::path::PathBuf;

use crate::temporal::{
    TemporalQuerySpec, delete_temporal_query_in_dir, list_temporal_queries_in_dir,
    save_temporal_query_in_dir,
};

pub fn save_temporal_query(spec: &TemporalQuerySpec) -> Result<PathBuf, String> {
    save_temporal_query_in_dir(&crate::ui_theme::resolve_vault_root_dir(), spec)
}

pub fn list_temporal_queries() -> Vec<TemporalQuerySpec> {
    list_temporal_queries_in_dir(&crate::ui_theme::resolve_vault_root_dir())
}

pub fn delete_temporal_query(query_id: &str) -> Result<bool, String> {
    delete_temporal_query_in_dir(&crate::ui_theme::resolve_vault_root_dir(), query_id)
}
