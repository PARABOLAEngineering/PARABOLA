//! CLI subcommands for Full-Vault Manual File Backup, Restore & Cloud Sync
//! (`parabola backup ...`).

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, io_err as cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};

#[derive(Args)]
pub struct BackupArgs {
    #[command(subcommand)]
    pub action: BackupSubcommand,
}

#[derive(Subcommand)]
pub enum BackupSubcommand {
    /// Show Vault inventory, backup settings, local snapshots, and detected cloud folders
    Status {
        #[arg(long)]
        json: bool,
    },
    /// Create a portable, BLAKE3-verified .parabola-backup archive (optionally encrypted & selective)
    Create {
        /// Destination archive file path (defaults to Vault/backups/parabola_backup_<timestamp>.parabola-backup)
        #[arg(long)]
        output: Option<String>,
        /// Optional human label stored in the archive metadata
        #[arg(long)]
        label: Option<String>,
        /// Exclude case media binary attachments to produce a compact chart-only archive
        #[arg(long)]
        no_media: bool,
        /// Encrypt backup payload with XChaCha20-Poly1305
        #[arg(long)]
        encrypt: bool,
        /// Custom backup passphrase (Argon2id + XChaCha20-Poly1305)
        #[arg(long)]
        passphrase: Option<String>,
        /// Seal encrypted backup with active Vault master key
        #[arg(long)]
        use_vault_key: bool,
        /// Platform screen-lock key (base64, optional)
        #[arg(long)]
        platform_key_b64: Option<String>,
        /// Optional non-secret reminder hint stored alongside encrypted archive
        #[arg(long)]
        key_hint: Option<String>,
        /// Limit selective backup to specific Case IDs (repeatable)
        #[arg(long = "case")]
        case_ids: Vec<String>,
        /// Limit selective backup to specific Chart IDs (repeatable)
        #[arg(long = "chart")]
        chart_ids: Vec<String>,
        /// Limit selective backup to specific Note IDs (repeatable)
        #[arg(long = "note")]
        note_ids: Vec<String>,
        /// Limit selective backup to specific Saved ZR Page IDs (repeatable)
        #[arg(long = "zr")]
        zr_ids: Vec<String>,
        /// Exclude global UI preferences, watches, and custom KB from selective archive
        #[arg(long)]
        no_prefs: bool,
        #[arg(long)]
        json: bool,
    },
    /// Verify BLAKE3 integrity and inspect contents of a .parabola-backup file without modifying disk
    Inspect {
        file: String,
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Restore Vault cases, notes, ZR pages, media, custom themes & watches from a .parabola-backup file
    Restore {
        file: String,
        /// merge (safe non-destructive merge) | replace (snapshot current Vault then replace)
        #[arg(long, default_value = "merge")]
        mode: String,
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// List available .parabola-backup files in the Vault backups directory or a custom folder
    List {
        #[arg(long)]
        dir: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Delete a local .parabola-backup snapshot file
    Delete {
        file: String,
    },
    /// Write a backup snapshot to an auto-detected or explicit iCloud / Google Drive sync folder
    SyncCloud {
        /// Provider tag (icloud | gdrive | folder)
        #[arg(long)]
        provider: Option<String>,
        /// Explicit destination cloud sync directory
        #[arg(long)]
        folder: Option<String>,
        #[arg(long)]
        no_media: bool,
        #[arg(long)]
        json: bool,
    },
    /// List items currently protected in the Vault Recovery Bin (`<vault>/trash/`)
    Trash {
        #[arg(long)]
        json: bool,
    },
    /// Restore a soft-deleted case, chart revision, note, ZR page, or media item from Recovery Bin
    RestoreTrash {
        trash_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Permanently delete a single Recovery Bin entry (irreversible; requires --yes)
    PurgeTrash {
        trash_id: String,
        #[arg(long)]
        yes: bool,
        #[arg(long)]
        json: bool,
    },
    /// Permanently empty all items in the Vault Recovery Bin (irreversible; requires --yes)
    EmptyTrash {
        #[arg(long)]
        yes: bool,
        #[arg(long)]
        json: bool,
    },
}

pub fn handle_backup_cli(args: BackupArgs) -> RecoveryResult<()> {
    match args.action {
        BackupSubcommand::Status { json } => match dispatch_intent_traced(&Command::GetBackupStatus) {
            CommandResult::BackupStatusResult { status } => {
                if json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&status).unwrap_or_default()
                    );
                } else {
                    println!("=== PARABOLA Backup Status ===");
                    println!("Vault:   {}", status.vault_root);
                    println!(
                        "Data:    {} cases, {} charts, {} notes, {} ZR pages, {} media, {} custom themes, {} watches, {} custom KB ({} factoids)",
                        status.case_count,
                        status.chart_count,
                        status.note_count,
                        status.zr_page_count,
                        status.media_file_count,
                        status.custom_theme_count,
                        status.pattern_watch_count,
                        status.user_knowledge_count,
                        status.user_factoid_count
                    );
                    println!(
                        "Config:  provider={}, auto_sync={}, include_media={}",
                        status.settings.preferred_provider,
                        status.settings.auto_backup_enabled,
                        status.settings.include_media
                    );
                    println!("Local snapshots: {}", status.local_backups.len());
                    if !status.detected_cloud_folders.is_empty() {
                        println!("Detected cloud folders:");
                        for c in &status.detected_cloud_folders {
                            println!(
                                "  - [{}] {} -> {} (writable={})",
                                c.provider, c.label, c.path, c.writable
                            );
                        }
                    }
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected backup status response"),
        },

        BackupSubcommand::Create {
            output,
            label,
            no_media,
            encrypt,
            passphrase,
            use_vault_key,
            platform_key_b64,
            key_hint,
            case_ids,
            chart_ids,
            note_ids,
            zr_ids,
            no_prefs,
            json,
        } => {
            let enc_flag = encrypt
                || passphrase.is_some()
                || use_vault_key
                || platform_key_b64.is_some();
            let cmd = Command::CreateVaultBackup {
                output_path: output,
                label,
                include_media: if no_media { Some(false) } else { None },
                provider_tag: Some("manual_file".to_string()),
                encrypt: if enc_flag { Some(true) } else { None },
                passphrase,
                use_vault_key: if use_vault_key { Some(true) } else { None },
                platform_key_b64,
                key_hint,
                case_ids,
                chart_ids,
                note_ids,
                zr_ids,
                include_preferences: if no_prefs { Some(false) } else { None },
            };
            match dispatch_intent_traced(&cmd) {
                CommandResult::BackupArchiveCreated { summary } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&summary).unwrap_or_default()
                        );
                    } else {
                        println!("Created backup: {}", summary.path);
                        println!(
                            "Integrity BLAKE3: {} ({} bytes, encrypted={}, selective={}, {} cases, {} charts, {} notes)",
                            summary.blake3_hex,
                            summary.size_bytes,
                            summary.encrypted,
                            summary.selective,
                            summary.case_count,
                            summary.chart_count,
                            summary.note_count,
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected backup create response"),
            }
        }

        BackupSubcommand::Inspect {
            file,
            passphrase,
            platform_key_b64,
            json,
        } => {
            match dispatch_intent_traced(&Command::InspectVaultBackup {
                path: file,
                passphrase,
                platform_key_b64,
            }) {
                CommandResult::BackupInspectionResult { inspection } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&inspection).unwrap_or_default()
                        );
                    } else {
                        let s = &inspection.summary;
                        println!("Backup File:   {}", s.path);
                        println!("Created UTC:   {}", s.created_utc);
                        println!(
                            "Verified:      {} (locked={}, encrypted={}, selective={}, BLAKE3 {})",
                            inspection.verified, inspection.locked, s.encrypted, s.selective, s.hash8
                        );
                        println!(
                            "Contents:      {} cases, {} charts, {} notes, {} ZR pages, {} media, {} custom themes, {} watches, {} custom KB ({} factoids)",
                            s.case_count,
                            s.chart_count,
                            s.note_count,
                            s.zr_page_count,
                            s.media_file_count,
                            s.custom_theme_count,
                            s.pattern_watch_count,
                            s.user_knowledge_count,
                            s.user_factoid_count
                        );
                        if !inspection.case_titles.is_empty() {
                            println!("Cases:         {}", inspection.case_titles.join(", "));
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected backup inspect response"),
            }
        }

        BackupSubcommand::Restore {
            file,
            mode,
            passphrase,
            platform_key_b64,
            json,
        } => {
            let cmd = Command::RestoreVaultBackup {
                path: file,
                mode: Some(mode),
                passphrase,
                platform_key_b64,
            };
            match dispatch_intent_traced(&cmd) {
                CommandResult::BackupRestored { report } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&report).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Restore complete ({} mode): {} cases, {} charts, {} notes, {} ZR pages, {} media, {} custom themes, {} watches, {} custom KB ({} factoids)",
                            report.mode,
                            report.restored_cases,
                            report.restored_charts,
                            report.restored_notes,
                            report.restored_zr_pages,
                            report.restored_media_files,
                            report.restored_custom_themes,
                            report.restored_pattern_watches,
                            report.restored_user_knowledge,
                            report.restored_user_factoids
                        );
                        if let Some(snap) = &report.pre_restore_snapshot_path {
                            println!("Safety snapshot saved at: {snap}");
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected backup restore response"),
            }
        }

        BackupSubcommand::List { dir, json } => {
            match dispatch_intent_traced(&Command::ListLocalBackups { dir }) {
                CommandResult::BackupListResult { backups } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&backups).unwrap_or_default()
                        );
                    } else if backups.is_empty() {
                        println!("No .parabola-backup files found.");
                    } else {
                        for b in &backups {
                            println!(
                                "{} | {} | {} | {} cases, {} charts | {}",
                                b.hash8, b.created_utc, b.file_name, b.case_count, b.chart_count, b.path
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected backup list response"),
            }
        }

        BackupSubcommand::Delete { file } => {
            match dispatch_intent_traced(&Command::DeleteLocalBackup { path: file.clone() }) {
                CommandResult::BackupDeleted { deleted, path } => {
                    if deleted {
                        println!("Deleted backup: {path}");
                    } else {
                        println!("Backup not found: {path}");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected backup delete response"),
            }
        }

        BackupSubcommand::SyncCloud {
            provider,
            folder,
            no_media,
            json,
        } => {
            let norm_provider = provider.map(|p| match p.trim().to_ascii_lowercase().as_str() {
                "gdrive" => "google_drive".to_string(),
                other => other.to_string(),
            });
            let cmd = Command::SyncCloudFolderBackup {
                folder_path: folder,
                provider_tag: norm_provider,
                include_media: if no_media { Some(false) } else { None },
            };
            match dispatch_intent_traced(&cmd) {
                CommandResult::BackupArchiveCreated { summary } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&summary).unwrap_or_default()
                        );
                    } else {
                        println!("Cloud folder backup synced: {}", summary.path);
                        println!(
                            "BLAKE3 {} ({} bytes)",
                            summary.hash8, summary.size_bytes
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected sync-cloud response"),
            }
        }

        BackupSubcommand::Trash { json } => match dispatch_intent_traced(&Command::ListTrash) {
            CommandResult::TrashListResult { items } => {
                if json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&items).unwrap_or_default()
                    );
                } else if items.is_empty() {
                    println!("Recovery Bin is empty.");
                } else {
                    for item in items {
                        println!(
                            "{} | {} | {} / {} | {} ({}) | {} bytes",
                            item.trash_id,
                            item.kind,
                            item.case_title,
                            item.item_label,
                            item.deleted_utc,
                            item.reason,
                            item.size_bytes
                        );
                    }
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected trash list response"),
        },

        BackupSubcommand::RestoreTrash { trash_id, json } => {
            match dispatch_intent_traced(&Command::RestoreTrashItem { trash_id }) {
                CommandResult::TrashRestoredResult { result } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&result).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Restored {} -> case '{}' item '{}'{}",
                            result.entry.item_label,
                            result.restored_case_id,
                            result.restored_item_id,
                            if result.renamed_due_to_conflict {
                                " (renamed to avoid overwrite)"
                            } else {
                                ""
                            }
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected trash restore response"),
            }
        }

        BackupSubcommand::PurgeTrash {
            trash_id,
            yes,
            json,
        } => {
            if !yes {
                return cli_err(
                    "Refusing permanent deletion without --yes. Pass --yes to permanently purge this Recovery Bin entry.",
                );
            }
            match dispatch_intent_traced(&Command::PurgeTrashItem {
                trash_id: trash_id.clone(),
            }) {
                CommandResult::TrashPurgedResult { removed_count } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::json!({
                                "purged": removed_count,
                                "trashId": trash_id,
                            })
                        );
                    } else {
                        println!("Permanently purged Recovery Bin item: {trash_id}");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected trash purge response"),
            }
        }

        BackupSubcommand::EmptyTrash { yes, json } => {
            if !yes {
                return cli_err(
                    "Refusing to empty Recovery Bin without --yes. Pass --yes to permanently erase all trashed entries.",
                );
            }
            match dispatch_intent_traced(&Command::EmptyTrash) {
                CommandResult::TrashPurgedResult { removed_count } => {
                    if json {
                        println!("{{\"removedCount\": {removed_count}}}");
                    } else {
                        println!("Permanently emptied Recovery Bin ({removed_count} item(s) removed).");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected empty trash response"),
            }
        }
    }
}
