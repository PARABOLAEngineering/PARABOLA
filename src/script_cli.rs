//! CLI subcommands for PARABOLA PowerGlove (`powerglove-v1`) & `.pcalc.json`
//! Case calculations (`parabola script ...`).
//! Routes every computation and vault operation through the Aphelion Intent Bus.

use std::path::Path;

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, io_err as cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::script::{ScriptExecutionResult, script_result_to_csv};

#[derive(Args, Debug, Clone)]
pub struct ScriptArgs {
    #[command(subcommand)]
    pub action: ScriptSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum ScriptSubcommand {
    /// Execute a PARABOLA PowerGlove expression or `.powerglove` file (optionally saving `.pcalc.json` into a Case)
    Run {
        /// Inline PARABOLA PowerGlove source (omit if using --file)
        script: Option<String>,
        /// Read script source from a local file
        #[arg(long, short = 'f')]
        file: Option<String>,
        /// Save output as a `.pcalc.json` calculation artifact in a Case (creates a Case if --case is omitted)
        #[arg(long)]
        save: bool,
        /// Target Vault Case ID to attach `.pcalc.json` to (implies --save)
        #[arg(long)]
        case: Option<String>,
        /// Title to use when creating a new Case automatically
        #[arg(long)]
        case_title: Option<String>,
        /// Title override for the saved `.pcalc.json` record
        #[arg(long)]
        calc_title: Option<String>,
        /// Optional researcher notes saved on the `.pcalc.json` record
        #[arg(long)]
        notes: Option<String>,
        /// Override max timeline evaluation steps
        #[arg(long)]
        max_steps: Option<usize>,
        /// Override max returned hits per section
        #[arg(long)]
        max_hits: Option<usize>,
        /// Optional path to write result JSON or CSV
        #[arg(long, short = 'o')]
        output: Option<String>,
        /// Print result rows as CSV instead of plain summary
        #[arg(long)]
        csv: bool,
        /// Emit structured JSON output
        #[arg(long)]
        json: bool,
    },
    /// Validate syntax and estimate evaluation step count without executing
    Validate {
        script: Option<String>,
        #[arg(long, short = 'f')]
        file: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Return context-aware autocomplete suggestions for PowerGlove Studio or Intent Console
    Complete {
        #[arg(long, default_value = "")]
        prefix: String,
        #[arg(long, default_value = "script")]
        context: String,
        #[arg(long)]
        json: bool,
    },
    /// Print the PARABOLA PowerGlove (`powerglove-v1`) language guide & built-in functions
    Guide {
        #[arg(long)]
        json: bool,
    },
    /// List ready-to-run PARABOLA PowerGlove recipes
    Examples {
        #[arg(long)]
        json: bool,
    },
    /// Export a `.pcalc.json` calculation file from a Vault Case
    Export {
        #[arg(long)]
        case: String,
        #[arg(long)]
        calc: String,
        #[arg(long, short = 'o')]
        output: String,
        #[arg(long)]
        json: bool,
    },
    /// Import a `.pcalc.json` calculation file into a Vault Case
    Import {
        #[arg(long)]
        case: String,
        #[arg(long)]
        path: String,
        #[arg(long)]
        json: bool,
    },
}

fn load_script_source(script: Option<String>, file: Option<String>) -> Result<String, String> {
    if let Some(path) = file {
        return std::fs::read_to_string(Path::new(&path))
            .map_err(|e| format!("Failed reading script file '{path}': {e}"));
    }
    match script {
        Some(s) if !s.trim().is_empty() => Ok(s),
        _ => Err("Provide either an inline script string or --file <path>".to_string()),
    }
}

fn print_execution_human(res: &ScriptExecutionResult) {
    println!("=== {} ({}) ===", res.title, res.language_version);
    println!("Summary: {}", res.summary);
    println!(
        "Steps:   {} | Hits: {} | Time: {} ms | Location: {} ({:.4}, {:.4})",
        res.steps_evaluated,
        res.hit_count,
        res.duration_ms,
        res.config.location_name,
        res.config.lat,
        res.config.lon
    );
    for chart in &res.charts {
        println!("  Chart @{}: {} ({})", chart.alias, chart.source_label, chart.utc_label);
    }
    for sec in &res.sections {
        println!("\n-- {} [{}] ({} rows) --", sec.heading, sec.kind, sec.rows.len());
        for (i, row) in sec.rows.iter().take(40).enumerate() {
            let mut parts = Vec::new();
            if let Some(lbl) = &row.label {
                parts.push(lbl.clone());
            }
            if let Some(s) = &row.start_utc {
                parts.push(format!("{s}..{}", row.end_utc.as_deref().unwrap_or(s)));
            } else if let Some(p) = &row.peak_utc {
                parts.push(p.clone());
            }
            if let Some(orb) = row.tightest_orb_deg {
                parts.push(format!("orb={orb:.3}°"));
            }
            if parts.is_empty() && !row.cells.is_empty() {
                parts.push(serde_json::to_string(&row.cells).unwrap_or_default());
            }
            println!("  {:>2}. {}", i + 1, parts.join(" | "));
        }
        if sec.rows.len() > 40 {
            println!("  ... ({} more rows; use --json or --csv)", sec.rows.len() - 40);
        }
    }
    for w in &res.warnings {
        println!("Warning: {w}");
    }
}

pub fn handle_script_cli(args: ScriptArgs) -> RecoveryResult<()> {
    match args.action {
        ScriptSubcommand::Run {
            script,
            file,
            save,
            case,
            case_title,
            calc_title,
            notes,
            max_steps,
            max_hits,
            output,
            csv,
            json,
        } => {
            let src = match load_script_source(script, file) {
                Ok(s) => s,
                Err(e) => return cli_err(e),
            };
            let persist = save || case.is_some();
            if persist {
                let res = dispatch_intent_traced(&Command::RunScriptToCase {
                    script: src,
                    case_id: case,
                    case_title,
                    calc_title,
                    notes,
                    max_steps,
                    max_hits,
                });
                match res {
                    CommandResult::ScriptSavedToCase {
                        case,
                        calculation,
                        created_new_case,
                    } => {
                        let exec_res = ScriptExecutionResult {
                            format: calculation.format.clone(),
                            language_version: calculation.language_version.clone(),
                            title: calculation.title.clone(),
                            script_source: calculation.script_source.clone(),
                            executed_utc: calculation.created_utc.clone(),
                            duration_ms: calculation.duration_ms,
                            steps_evaluated: calculation.steps_evaluated,
                            hit_count: calculation.hit_count,
                            summary: calculation.summary.clone(),
                            config: calculation.config.clone(),
                            charts: calculation.charts.clone(),
                            sections: calculation.sections.clone(),
                            warnings: calculation.warnings.clone(),
                        };
                        if let Some(out) = &output {
                            let body = if csv {
                                script_result_to_csv(&exec_res)
                            } else {
                                serde_json::to_string_pretty(&calculation).unwrap_or_default()
                            };
                            if let Err(e) = std::fs::write(out, body) {
                                return cli_err(format!("Failed writing '{out}': {e}"));
                            }
                        }
                        if json {
                            println!(
                                "{}",
                                serde_json::to_string_pretty(&serde_json::json!({
                                    "caseId": case.id,
                                    "caseTitle": case.title,
                                    "createdNewCase": created_new_case,
                                    "calculation": calculation,
                                }))
                                .unwrap_or_default()
                            );
                        } else if csv {
                            print!("{}", script_result_to_csv(&exec_res));
                        } else {
                            print_execution_human(&exec_res);
                            println!(
                                "\nSaved `.pcalc.json` '{}' in Case '{}' ({}){}",
                                calculation.id,
                                case.title,
                                case.id,
                                if created_new_case { " [new case]" } else { "" }
                            );
                        }
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => cli_err(reason),
                    _ => cli_err("Unexpected RunScriptToCase response"),
                }
            } else {
                let res = dispatch_intent_traced(&Command::RunParabolaScript {
                    script: src,
                    max_steps,
                    max_hits,
                });
                match res {
                    CommandResult::ParabolaScriptExecuted { result } => {
                        if let Some(out) = &output {
                            let body = if csv {
                                script_result_to_csv(&result)
                            } else {
                                serde_json::to_string_pretty(&result).unwrap_or_default()
                            };
                            if let Err(e) = std::fs::write(out, body) {
                                return cli_err(format!("Failed writing '{out}': {e}"));
                            }
                        }
                        if json {
                            println!(
                                "{}",
                                serde_json::to_string_pretty(&result).unwrap_or_default()
                            );
                        } else if csv {
                            print!("{}", script_result_to_csv(&result));
                        } else {
                            print_execution_human(&result);
                        }
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => cli_err(reason),
                    _ => cli_err("Unexpected RunParabolaScript response"),
                }
            }
        }
        ScriptSubcommand::Validate { script, file, json } => {
            let src = match load_script_source(script, file) {
                Ok(s) => s,
                Err(e) => return cli_err(e),
            };
            match dispatch_intent_traced(&Command::ValidateParabolaScript { script: src }) {
                CommandResult::ParabolaScriptValidated { report } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&report).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Valid: {} | Estimated steps: {} | Bodies: {}",
                            report.valid,
                            report.estimated_steps,
                            report.referenced_bodies.join(", ")
                        );
                        for d in &report.diagnostics {
                            println!("  L{}:{} [{}] {}", d.line, d.column, d.severity, d.message);
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected ValidateParabolaScript response"),
            }
        }
        ScriptSubcommand::Complete {
            prefix,
            context,
            json,
        } => {
            match dispatch_intent_traced(&Command::GetScriptCompletions {
                prefix,
                context: Some(context),
            }) {
                CommandResult::ScriptCompletions { items } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&items).unwrap_or_default()
                        );
                    } else {
                        for item in &items {
                            println!("[{}] {} — {}", item.kind, item.signature, item.detail);
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected GetScriptCompletions response"),
            }
        }
        ScriptSubcommand::Guide { json } | ScriptSubcommand::Examples { json } => {
            let show_examples_only = matches!(args.action, ScriptSubcommand::Examples { .. });
            match dispatch_intent_traced(&Command::GetScriptLanguageGuide) {
                CommandResult::ScriptLanguageGuide { guide } => {
                    if json {
                        if show_examples_only {
                            println!(
                                "{}",
                                serde_json::to_string_pretty(&guide.recipes).unwrap_or_default()
                            );
                        } else {
                            println!(
                                "{}",
                                serde_json::to_string_pretty(&guide).unwrap_or_default()
                            );
                        }
                    } else if show_examples_only {
                        for r in &guide.recipes {
                            println!("=== {} ({}) ===\n{}\n{}\n", r.title, r.id, r.description, r.script);
                        }
                    } else {
                        println!("{} ({})\n{}\n", guide.title, guide.version, guide.tagline);
                        for sec in &guide.sections {
                            println!("## {}\n{}\n{}\n", sec.title, sec.summary, sec.body);
                            if let Some(ex) = &sec.example {
                                println!("Example:\n{ex}\n");
                            }
                        }
                        println!("## Built-in Predicates & Functions");
                        for f in &guide.functions {
                            println!("- {} -> {} : {}", f.signature, f.returns, f.description);
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected GetScriptLanguageGuide response"),
            }
        }
        ScriptSubcommand::Export {
            case,
            calc,
            output,
            json,
        } => {
            match dispatch_intent_traced(&Command::ExportCaseCalculation {
                case_id: case,
                calc_id: calc,
                output_path: output,
            }) {
                CommandResult::CalculationExported { path, bytes } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&serde_json::json!({
                                "path": path,
                                "bytes": bytes,
                            }))
                            .unwrap_or_default()
                        );
                    } else {
                        println!("Exported calculation to {path} ({bytes} bytes)");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected ExportCaseCalculation response"),
            }
        }
        ScriptSubcommand::Import { case, path, json } => {
            match dispatch_intent_traced(&Command::ImportCaseCalculation {
                case_id: case,
                path,
            }) {
                CommandResult::CaseDetail { case } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&case).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Imported `.pcalc.json` into Case '{}' ({} calculations total)",
                            case.title,
                            case.calculations.len()
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected ImportCaseCalculation response"),
            }
        }
    }
}
