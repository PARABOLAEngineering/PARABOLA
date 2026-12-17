//! CLI subcommands for the PARABOLA Browser Recon Tool & Native Messaging Host.

use std::fs;

use clap::{Args, Subcommand};

use crate::error::{ParabolaError, ParabolaErrorKind, RecoveryResult};
use crate::intent::{Command, CommandResult};
use crate::recon::{
    RECON_FIREFOX_EXT_ID, install_native_messaging_hosts, parse_recon_dossier, recon_host_status,
};
use crate::recon_host::run_native_messaging_host;

#[derive(Args, Debug, Clone)]
pub struct ReconArgs {
    #[command(subcommand)]
    pub sub: ReconSub,
}

#[derive(Subcommand, Debug, Clone)]
pub enum ReconSub {
    /// Run the WebExtensions Native Messaging stdio loop (invoked by Chrome/Firefox/Edge/Brave/Safari)
    #[command(alias = "native-host")]
    Host,
    /// Generate & install NativeMessagingHosts JSON manifests across desktop browsers
    InstallHost {
        /// Chromium extension ID(s), comma-separated (from chrome://extensions)
        #[arg(long)]
        chrome_id: Option<String>,
        /// Firefox/LibreWolf extension ID
        #[arg(long, default_value = RECON_FIREFOX_EXT_ID)]
        firefox_id: String,
        /// Optional override path to the `parabola_cli` binary
        #[arg(long)]
        host_bin: Option<String>,
        /// Print target paths and manifest previews without writing files
        #[arg(long)]
        dry_run: bool,
        #[arg(long)]
        json: bool,
    },
    /// Show Native Messaging host status, Vault location, GUI binary & browser targets
    Status {
        #[arg(long)]
        chrome_id: Option<String>,
        #[arg(long, default_value = RECON_FIREFOX_EXT_ID)]
        firefox_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Launch PARABOLA Desktop directly into a specific Case (or the Vault)
    Launch {
        #[arg(long)]
        case: Option<String>,
        #[arg(long)]
        chart: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Save a Recon dossier JSON file through the Intent Bus (optionally launching PARABOLA Desktop)
    Save {
        /// Dossier JSON, or the .parabola file exported by the extension
        file: String,
        #[arg(long)]
        launch: bool,
        #[arg(long)]
        json: bool,
    },
}

fn split_chrome_ids(raw: Option<String>) -> Vec<String> {
    raw.unwrap_or_default()
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .collect()
}

pub fn handle_recon_cli(args: ReconArgs) -> RecoveryResult<()> {
    match args.sub {
        ReconSub::Host => match run_native_messaging_host() {
            Ok(()) => RecoveryResult::Success(()),
            Err(reason) => RecoveryResult::Fatal(ParabolaError::new(
                ParabolaErrorKind::IoError,
                &reason,
            )),
        },
        ReconSub::InstallHost {
            chrome_id,
            firefox_id,
            host_bin,
            dry_run,
            json,
        } => {
            let ids = split_chrome_ids(chrome_id);
            match install_native_messaging_hosts(&ids, &firefox_id, host_bin.as_deref(), dry_run) {
                Ok(status) => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&status).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "{} Native Messaging host `{}`",
                            if dry_run { "Previewed" } else { "Installed" },
                            status.host_name
                        );
                        println!("  Wrapper:    {}", status.wrapper_path);
                        println!("  CLI binary: {}", status.cli_binary_path);
                        println!("  Vault dir:  {}", status.vault_dir);
                        for t in &status.targets {
                            println!(
                                "  [{:<8}] {} -> {}",
                                if t.installed { "OK" } else { "PREVIEW" },
                                t.browser,
                                t.manifest_path
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                Err(reason) => RecoveryResult::Fatal(ParabolaError::new(
                    ParabolaErrorKind::IoError,
                    &reason,
                )),
            }
        }
        ReconSub::Status {
            chrome_id,
            firefox_id,
            json,
        } => {
            let ids = split_chrome_ids(chrome_id);
            let status = recon_host_status(&ids, &firefox_id, None);
            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&status).unwrap_or_default()
                );
            } else {
                println!("PARABOLA Recon Host: {}", status.host_name);
                println!("  Wrapper path:    {}", status.wrapper_path);
                println!("  CLI binary:      {}", status.cli_binary_path);
                println!(
                    "  GUI binary:      {}",
                    status.gui_binary_path.as_deref().unwrap_or("(not detected)")
                );
                println!("  apheliond:       {}", status.daemon_available);
                println!("  Vault dir:       {}", status.vault_dir);
                for t in &status.targets {
                    println!(
                        "  {:<18} [{}] {}",
                        t.browser,
                        if t.installed { "installed" } else { "not installed" },
                        t.manifest_path
                    );
                }
            }
            RecoveryResult::Success(())
        }
        ReconSub::Launch { case, chart, json } => {
            let cmd = Command::LaunchParabolaGui {
                case_id: case,
                chart_id: chart,
                deep_link_uri: None,
            };
            crate::cli_dispatch!(
                &cmd,
                ParabolaErrorKind::IoError,
                CommandResult::GuiLaunched { result } => {
                    crate::error::print_json_or(json, &result, |r| {
                        println!("{} (launched={}) — {}", r.message, r.launched, r.deep_link_uri);
                    });
                },
                "Unexpected LaunchParabolaGui response"
            )
        }
        ReconSub::Save { file, launch, json } => {
            let text = match fs::read_to_string(&file) {
                Ok(t) => t,
                Err(e) => {
                    return RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::IoError,
                        &format!("Failed to read {file}: {e}"),
                    ));
                }
            };
            let mut dossier = match parse_recon_dossier(&text) {
                Ok(d) => d,
                Err(e) => {
                    return RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::CorruptedCaseFile,
                        &format!("Invalid Recon dossier JSON: {e}"),
                    ));
                }
            };
            if launch {
                dossier.launch_gui = true;
            }
            crate::cli_dispatch!(
                &Command::SaveReconDossier { dossier },
                ParabolaErrorKind::IoError,
                CommandResult::ReconDossierSaved { result } => {
                    crate::error::print_json_or(json, &result, |r| {
                        println!(
                            "Saved Recon Case `{}` ({}) — {} charts, {} notes, {} media; deep link: {}",
                            r.case.title,
                            r.case.id,
                            r.synced_chart_ids.len(),
                            r.synced_note_ids.len(),
                            r.synced_media_ids.len(),
                            r.deep_link_uri
                        );
                    });
                },
                "Unexpected SaveReconDossier response"
            )
        }
    }
}
