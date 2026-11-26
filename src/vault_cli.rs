//! CLI subcommands for Full-Vault & Selective Item Encryption (`parabola vault ...`).
//! Routes every command through the Aphelion Intent Bus.

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, io_err as cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};

#[derive(Args, Debug, Clone)]
pub struct VaultArgs {
    #[command(subcommand)]
    pub action: VaultSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum VaultSubcommand {
    /// Show vault & selective item encryption and lock status
    Status {
        #[arg(long)]
        json: bool,
    },
    /// Enable full-vault XChaCha20-Poly1305 encryption at rest
    Encrypt {
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        passphrase_env: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        platform_key_alias: Option<String>,
        #[arg(long, default_value_t = true)]
        encrypt_backups: bool,
        #[arg(long, default_value_t = 15)]
        auto_lock_minutes: u32,
        #[arg(long)]
        json: bool,
    },
    /// Decrypt the whole vault back to plaintext (preserving independently protected items)
    Decrypt {
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        passphrase_env: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Unlock the vault into session memory
    Unlock {
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        passphrase_env: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Lock the vault and zeroize in-memory keys
    Lock {
        #[arg(long)]
        json: bool,
    },
    /// Change vault passphrase or credential slots
    Passwd {
        #[arg(long)]
        current_passphrase: Option<String>,
        #[arg(long)]
        new_passphrase: Option<String>,
        #[arg(long)]
        new_passphrase_env: Option<String>,
        #[arg(long)]
        clear_passphrase: bool,
        #[arg(long)]
        clear_platform_lock: bool,
        #[arg(long)]
        json: bool,
    },
    /// Encrypt a specific case, chart, note, ZR page, or media item alone
    EncryptItem {
        /// Scope kind: case | chart | note | zr_page | media
        #[arg(long)]
        scope: String,
        #[arg(long)]
        case: String,
        #[arg(long)]
        item: Option<String>,
        #[arg(long)]
        use_vault_key: bool,
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        passphrase_env: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        platform_key_alias: Option<String>,
        #[arg(long)]
        hint: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Decrypt a selectively encrypted case/chart/note/ZR/media item
    DecryptItem {
        #[arg(long)]
        scope: String,
        #[arg(long)]
        case: String,
        #[arg(long)]
        item: Option<String>,
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        passphrase_env: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Unlock a selectively protected item in session memory
    UnlockItem {
        #[arg(long)]
        scope: String,
        #[arg(long)]
        case: String,
        #[arg(long)]
        item: Option<String>,
        #[arg(long)]
        passphrase: Option<String>,
        #[arg(long)]
        passphrase_env: Option<String>,
        #[arg(long)]
        platform_key_b64: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Lock a selectively protected item in session memory
    LockItem {
        #[arg(long)]
        scope: String,
        #[arg(long)]
        case: String,
        #[arg(long)]
        item: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

fn resolve_secret(direct: Option<String>, env_name: Option<String>) -> Option<String> {
    if direct.is_some() {
        return direct;
    }
    env_name.and_then(|k| std::env::var(k).ok()).filter(|s| !s.is_empty())
}

fn handle_status_res(res: CommandResult, json: bool) -> RecoveryResult<()> {
    match res {
        CommandResult::VaultSecurityStatus { status } => {
            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&status).unwrap_or_default()
                );
            } else {
                println!("=== PARABOLA Vault Security ===");
                println!("Vault:            {}", status.vault_root);
                println!("Encrypted:        {}", status.vault_encrypted);
                println!("Unlocked:         {}", status.unlocked);
                println!("Auth mode:        {}", status.auth_mode);
                println!("Auto-lock (min):  {}", status.auto_lock_minutes);
                println!("Encrypt backups:  {}", status.encrypt_backups_by_default);
                println!("Protected items:  {}", status.protected_items.len());
                for item in &status.protected_items {
                    println!(
                        "  - [{}] case={} item={:?} mode={} unlocked={}",
                        item.scope_kind,
                        item.case_id,
                        item.item_id,
                        item.auth_mode,
                        item.unlocked
                    );
                }
            }
            RecoveryResult::Success(())
        }
        CommandResult::Error { reason } => cli_err(reason),
        _ => cli_err("Unexpected vault security response"),
    }
}

pub fn handle_vault_cli(args: VaultArgs) -> RecoveryResult<()> {
    match args.action {
        VaultSubcommand::Status { json } => {
            handle_status_res(dispatch_intent_traced(&Command::GetVaultSecurityStatus), json)
        }
        VaultSubcommand::Encrypt {
            passphrase,
            passphrase_env,
            platform_key_b64,
            platform_key_alias,
            encrypt_backups,
            auto_lock_minutes,
            json,
        } => {
            let pass = resolve_secret(passphrase, passphrase_env);
            let res = dispatch_intent_traced(&Command::EnableVaultEncryption {
                passphrase: pass,
                platform_key_b64,
                platform_key_alias,
                encrypt_backups_by_default: Some(encrypt_backups),
                auto_lock_minutes: Some(auto_lock_minutes),
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::Decrypt {
            passphrase,
            passphrase_env,
            platform_key_b64,
            json,
        } => {
            let pass = resolve_secret(passphrase, passphrase_env);
            let res = dispatch_intent_traced(&Command::DisableVaultEncryption {
                passphrase: pass,
                platform_key_b64,
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::Unlock {
            passphrase,
            passphrase_env,
            platform_key_b64,
            json,
        } => {
            let pass = resolve_secret(passphrase, passphrase_env);
            let res = dispatch_intent_traced(&Command::UnlockVault {
                passphrase: pass,
                platform_key_b64,
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::Lock { json } => {
            handle_status_res(dispatch_intent_traced(&Command::LockVault), json)
        }
        VaultSubcommand::Passwd {
            current_passphrase,
            new_passphrase,
            new_passphrase_env,
            clear_passphrase,
            clear_platform_lock,
            json,
        } => {
            let new_pass = resolve_secret(new_passphrase, new_passphrase_env);
            let res = dispatch_intent_traced(&Command::ChangeVaultPassphrase {
                current_passphrase,
                current_platform_key_b64: None,
                new_passphrase: new_pass,
                new_platform_key_b64: None,
                new_platform_key_alias: None,
                clear_passphrase,
                clear_platform_lock,
                auto_lock_minutes: None,
                encrypt_backups_by_default: None,
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::EncryptItem {
            scope,
            case,
            item,
            use_vault_key,
            passphrase,
            passphrase_env,
            platform_key_b64,
            platform_key_alias,
            hint,
            json,
        } => {
            let pass = resolve_secret(passphrase, passphrase_env);
            let res = dispatch_intent_traced(&Command::EncryptVaultItem {
                scope_kind: scope,
                case_id: case,
                item_id: item,
                use_vault_key,
                passphrase: pass,
                platform_key_b64,
                platform_key_alias,
                label_hint: hint,
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::DecryptItem {
            scope,
            case,
            item,
            passphrase,
            passphrase_env,
            platform_key_b64,
            json,
        } => {
            let pass = resolve_secret(passphrase, passphrase_env);
            let res = dispatch_intent_traced(&Command::DecryptVaultItem {
                scope_kind: scope,
                case_id: case,
                item_id: item,
                passphrase: pass,
                platform_key_b64,
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::UnlockItem {
            scope,
            case,
            item,
            passphrase,
            passphrase_env,
            platform_key_b64,
            json,
        } => {
            let pass = resolve_secret(passphrase, passphrase_env);
            let res = dispatch_intent_traced(&Command::UnlockVaultItem {
                scope_kind: scope,
                case_id: case,
                item_id: item,
                passphrase: pass,
                platform_key_b64,
            });
            handle_status_res(res, json)
        }
        VaultSubcommand::LockItem {
            scope,
            case,
            item,
            json,
        } => {
            let res = dispatch_intent_traced(&Command::LockVaultItem {
                scope_kind: scope,
                case_id: case,
                item_id: item,
            });
            handle_status_res(res, json)
        }
    }
}
