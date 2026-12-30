use crate::benchmark;
use crate::commands::{Cli, Commands, OpsSub};
use crate::error::RecoveryResult;
use crate::importer;
use crate::ops;

/// ============================================================
/// Main dispatcher — permanent, stable, future-proof
/// You should never need to modify this again.
/// ============================================================
pub fn dispatch(cli: Cli) {
    laminar_one::ensure_ephe_blob_mounted();
    benchmark::init(cli.benchmark);
    if cli.license {
        crate::ui_cli::print_license_summary();
        return;
    }
    let Some(command) = cli.command else {
        use clap::CommandFactory;
        let _ = Cli::command().print_help();
        println!();
        std::process::exit(2);
    };
    let result = benchmark::run("cli::dispatch", || match command {
        // --------------------------------------------------------
        // OPS SUBCOMMAND
        // --------------------------------------------------------
        Commands::Ops { sub } => benchmark::run("commands::ops", || dispatch_ops(sub)),

        // --------------------------------------------------------
        // IMPORT (list of subjects/cases)
        // --------------------------------------------------------
        Commands::Import { file } => benchmark::run("commands::import", move || {
            let root = crate::ui_theme::resolve_vault_root_dir();

            // Ensure vault structure exists
            // We panic here if we can't create directories, as it's a system failure
            std::fs::create_dir_all(root.join("cases"))
                .expect("failed to create Vault cases directory");

            if crate::import_cli::is_rival_format_path(&file) {
                match crate::rival_import::parse_import_file(&file, None) {
                    Ok(batch) => match crate::rival_import::commit_import_batch(&batch, "inbox_case", None, None, true) {
                        Ok(report) => {
                            println!(
                                "Rival import [{}]: imported {} / {} charts (inbox: {:?})",
                                report.format_detected,
                                report.imported_count,
                                report.parsed_count,
                                report.inbox_case_id
                            );
                            RecoveryResult::Success(())
                        }
                        Err(e) => RecoveryResult::Fatal(crate::error::ParabolaError::new(
                            crate::error::ParabolaErrorKind::IoError,
                            &e,
                        )),
                    },
                    Err(e) => RecoveryResult::Fatal(crate::error::ParabolaError::new(
                        crate::error::ParabolaErrorKind::IoError,
                        &e,
                    )),
                }
            } else {
                // Run legacy importer
                benchmark::run("importer::import_file", || {
                    importer::import_file(&file, &root)
                })
            }
        }),
        // --------------------------------------------------------
        // COMPUTE CASE TO JSON
        // --------------------------------------------------------
        Commands::ComputeCase { file } => benchmark::run("commands::compute_case", move || {
            crate::cli::handle_compute_case(&file)
        }),
        // --------------------------------------------------------
        // INTENT BUS DISPATCH
        // --------------------------------------------------------
        Commands::Intent { expr } => benchmark::run("commands::intent", move || {
            match crate::intent::parse_intent_string(&expr) {
                Ok(cmd) => {
                    let res = crate::intent::dispatch_intent_traced(&cmd);
                    println!("{}", serde_json::to_string_pretty(&res).unwrap_or_default());
                    if let crate::intent::CommandResult::Error { reason } = res {
                        RecoveryResult::Fatal(crate::error::ParabolaError::new(
                            crate::error::ParabolaErrorKind::CalculationError,
                            &reason,
                        ))
                    } else {
                        RecoveryResult::Success(())
                    }
                }
                Err(reason) => RecoveryResult::Fatal(crate::error::ParabolaError::new(
                    crate::error::ParabolaErrorKind::CalculationError,
                    &reason,
                )),
            }
        }),

        // --------------------------------------------------------
        // SYNASTRY SUITE (relationship astrology)
        // --------------------------------------------------------
        Commands::Synastry(args) => benchmark::run("commands::synastry", move || {
            crate::synastry_cli::handle_synastry_cli(args)
        }),

        // --------------------------------------------------------
        // ADVANCED SIDEREAL ENGINE (LAMINAR ONE)
        // --------------------------------------------------------
        Commands::Sidereal(args) => benchmark::run("commands::sidereal", move || {
            crate::sidereal_cli::handle_sidereal_cli(args)
        }),
        Commands::Laminar { inner } => benchmark::run("commands::laminar", move || match inner {
            crate::sidereal_cli::LaminarSubcommand::Sidereal(args) => {
                crate::sidereal_cli::handle_sidereal_cli(args)
            }
        }),
        Commands::Media(args) => benchmark::run("commands::media", move || {
            crate::media_cli::handle_media_cli(args)
        }),
        Commands::Patterns(args) => benchmark::run("commands::patterns", move || {
            crate::patterns_cli::handle_patterns_cli(args)
        }),
        Commands::Theme(args) => benchmark::run("commands::theme", move || {
            crate::ui_cli::handle_theme_cli(args)
        }),
        Commands::A11y(args) => benchmark::run("commands::a11y", move || {
            crate::ui_cli::handle_a11y_cli(args)
        }),
        Commands::Backup(args) => benchmark::run("commands::backup", move || {
            crate::backup_cli::handle_backup_cli(args)
        }),
        Commands::Timeline(args) => benchmark::run("commands::timeline", move || {
            crate::timeline_cli::handle_timeline_cli(args)
        }),
        Commands::Wind(args) => benchmark::run("commands::wind", move || {
            crate::winding_cli::handle_wind_cli(args)
        }),
        Commands::Stickers(args) => benchmark::run("commands::stickers", move || {
            crate::stickers_cli::handle_stickers_cli(args)
        }),
        Commands::Knowledge(args) => benchmark::run("commands::knowledge", move || {
            crate::knowledge_cli::handle_knowledge_cli(args)
        }),
        Commands::Defaults(args) => benchmark::run("commands::defaults", move || {
            crate::ui_cli::handle_defaults_cli(args)
        }),
        Commands::Profile(args) => benchmark::run("commands::profile", move || {
            crate::ui_cli::handle_profile_cli(args)
        }),
        Commands::MassImport(args) => benchmark::run("commands::mass_import", move || {
            crate::import_cli::handle_import_cli(args)
        }),
        Commands::Case(args) => benchmark::run("commands::case", move || {
            crate::import_cli::handle_case_cli(args)
        }),
        Commands::Recon(args) => benchmark::run("commands::recon", move || {
            crate::recon_cli::handle_recon_cli(args)
        }),
        Commands::Workspace(args) => benchmark::run("commands::workspace", move || {
            crate::ui_cli::handle_workspace_cli(args)
        }),
        Commands::Parts(args) => benchmark::run("commands::parts", move || {
            crate::ui_cli::handle_parts_cli(args)
        }),
        Commands::Stars(args) => benchmark::run("commands::stars", move || {
            crate::ui_cli::handle_stars_cli(args)
        }),
        Commands::Asteroids(args) => benchmark::run("commands::asteroids", move || {
            crate::ui_cli::handle_asteroids_cli(args)
        }),
        Commands::License { json } => benchmark::run("commands::license", move || {
            crate::ui_cli::handle_license_cli(json)
        }),
        Commands::Vault(args) => benchmark::run("commands::vault", move || {
            crate::vault_cli::handle_vault_cli(args)
        }),
        Commands::Notify(args) => benchmark::run("commands::notify", move || {
            crate::notify_cli::handle_notify_cli(args)
        }),
        Commands::Script(args) => benchmark::run("commands::script", move || {
            crate::script_cli::handle_script_cli(args)
        }),
        Commands::Export(args) => benchmark::run("commands::export", move || {
            crate::export_cli::handle_export_cli(args)
        }),
        Commands::Lan(args) => benchmark::run("commands::lan", move || {
            crate::lan_cli::handle_lan_cli(args)
        }),
        Commands::Dasha(args) => benchmark::run("commands::dasha", move || {
            crate::dasha_cli::handle_dasha_cli(args)
        }),
        Commands::Widget(args) => benchmark::run("commands::widget", move || {
            crate::widgets_cli::handle_widget_cli(args)
        }),
        Commands::Jyotish(args) => benchmark::run("commands::jyotish", move || {
            crate::research_cli::handle_jyotish_cli(args)
        }),
        Commands::Jaimini(args) => benchmark::run("commands::jaimini", move || {
            crate::research_cli::handle_jaimini_cli(args)
        }),
        Commands::Panchanga(args) => benchmark::run("commands::panchanga", move || {
            crate::research_cli::handle_panchanga_cli(args)
        }),
        Commands::Muhurta(args) => benchmark::run("commands::muhurta", move || {
            crate::research_cli::handle_muhurta_cli(args)
        }),
        Commands::Tajika(args) => benchmark::run("commands::tajika", move || {
            crate::research_cli::handle_tajika_cli(args)
        }),
        Commands::Kp(args) => benchmark::run("commands::kp", move || {
            crate::research_cli::handle_kp_cli(args)
        }),
        Commands::Tropical(args) => benchmark::run("commands::tropical", move || {
            crate::research_cli::handle_tropical_cli(args)
        }),
        Commands::Master(args) => benchmark::run("commands::master", move || {
            crate::research_cli::handle_master_cli(args)
        }),
        Commands::Query(args) => benchmark::run("commands::query", move || {
            crate::research_cli::handle_query_cli(args)
        }),
        Commands::Find(args) => benchmark::run("commands::find", move || {
            crate::research_cli::handle_find_cli(args)
        }),
        Commands::Elections(args) => benchmark::run("commands::elections", move || {
            crate::research_cli::handle_election_cli(args)
        }),
        // --------------------------------------------------------
        // LOCATION RESOLUTION (optional future command)
        // Uncomment if your CLI includes this variant:
        //
        // Commands::Resolve { query } => {
        //     if let Some(loc) = crate::location::find_city(&query) {
        //         println!("{:#?}", loc);
        //         RecoveryResult::Success(())
        //     } else {
        //         eprintln!("Could not resolve location '{}'", query);
        //         RecoveryResult::Success(()) // or Fatal?
        //     }
        // }
        // --------------------------------------------------------
    });

    handle_result(result);
    benchmark::print_report();
}

/// ============================================================
/// OPS SUBCOMMAND
/// These call directly into ops.rs
/// ============================================================
fn dispatch_ops(sub: OpsSub) -> RecoveryResult<()> {
    match sub {
        OpsSub::List => benchmark::run("ops::list", || ops::handle_list()),
        OpsSub::Find { name } => benchmark::run("ops::find", || ops::handle_find(&name)),
        OpsSub::Info { id } => benchmark::run("ops::info", || ops::handle_info(id)),
    }
}

fn handle_result<T>(res: RecoveryResult<T>) {
    match res {
        RecoveryResult::Success(_) => {}
        RecoveryResult::Recovered { data: _, note } => {
            eprintln!("Recovered: {}", note);
        }
        RecoveryResult::NeedsUserInput(prompt) => {
            eprintln!("Input needed: {}", prompt.prompt);
        }
        RecoveryResult::Fatal(e) => {
            eprintln!("Error: {}", e.message);
            if let Some(d) = e.detail {
                eprintln!("Detail: {}", d);
            }
            if let Some(h) = e.hint {
                eprintln!("Hint: {}", h);
            }
            benchmark::print_report();
            std::process::exit(1);
        }
    }
}
