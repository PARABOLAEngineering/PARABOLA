//! CLI subcommands for universal rival chart mass-importing (`mass-import` / `rival-import`)
//! and case chart filing/moving (`case move-chart`, `case attach-new`, `case list`, `case show`).

use std::io::Read;

use clap::{Args, Subcommand};

use crate::cases::{CaseChartInput, get_case, list_cases};
use crate::error::{ParabolaError, ParabolaErrorKind, RecoveryResult};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::rival_import::{
    ParsedImportBatch, commit_import_batch, parse_import_file,
};

#[derive(Args, Debug, Clone)]
pub struct ImportArgs {
    #[command(subcommand)]
    pub sub: ImportSub,
}

#[derive(Subcommand, Debug, Clone)]
pub enum ImportSub {
    /// List all supported rival file & AI/deep-link formats
    Formats {
        #[arg(long)]
        json: bool,
    },
    /// Parse & preview a rival chart file without writing to the Vault
    Preview {
        /// File path (.chd, .xml, .json, .qck, .aaf, .as, .zbs, .csv, .tsv, .sfcht, .html, .txt)
        file: String,
        #[arg(long)]
        format: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Mass-import one or more rival chart files into PARABOLA Cases
    Files {
        #[arg(required = true)]
        files: Vec<String>,
        #[arg(long)]
        format: Option<String>,
        #[command(flatten)]
        opts: ImportCommitOpts,
    },
    /// Extract birth/event charts from pasted text, URL, JSON, HTML, or stdin
    Extract {
        #[arg(long)]
        text: Option<String>,
        #[arg(long)]
        stdin: bool,
        #[arg(long)]
        preview_only: bool,
        #[command(flatten)]
        opts: ImportCommitOpts,
    },
}

#[derive(Args, Debug, Clone)]
pub struct ImportCommitOpts {
    /// Import strategy: smart (1 opens / >1 Inbox), per-case, inbox, or case
    #[arg(long, default_value = "smart")]
    pub mode: String,
    /// Target Case ID when --mode case is selected
    #[arg(long)]
    pub case: Option<String>,
    /// Custom Import Inbox case title
    #[arg(long)]
    pub inbox_title: Option<String>,
    #[arg(long)]
    pub force_save: bool,
    #[arg(long)]
    pub json: bool,
}

#[derive(Args, Debug, Clone)]
pub struct CaseContactOpts {
    pub case_id: String,
    pub chart_id: String,
    #[arg(long)]
    pub designation: Option<String>,
    #[arg(long)]
    pub alerts: Option<bool>,
    #[arg(long)]
    pub clear_alerts: bool,
    #[arg(long)]
    pub full_name: Option<String>,
    #[arg(long)]
    pub email: Option<String>,
    #[arg(long)]
    pub phone: Option<String>,
    #[arg(long)]
    pub street: Option<String>,
    #[arg(long)]
    pub city: Option<String>,
    #[arg(long)]
    pub region: Option<String>,
    #[arg(long)]
    pub postal: Option<String>,
    #[arg(long)]
    pub country: Option<String>,
    #[arg(long)]
    pub org: Option<String>,
    #[arg(long)]
    pub website: Option<String>,
    #[arg(long)]
    pub notes: Option<String>,
    #[arg(long)]
    pub clear: bool,
    #[arg(long)]
    pub json: bool,
}

#[derive(Args, Debug, Clone)]
pub struct CaseCliArgs {
    #[command(subcommand)]
    pub sub: CaseSub,
}

#[derive(Subcommand, Debug, Clone)]
pub enum CaseSub {
    /// List all Cases in the Vault
    List {
        #[arg(long)]
        json: bool,
    },
    /// Show details and charts inside a Case
    Show {
        case_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Move or copy a chart from one Case to another (e.g. from Import Inbox)
    MoveChart {
        from_case: String,
        chart_id: String,
        #[arg(long)]
        to: String,
        #[arg(long)]
        copy: bool,
        #[arg(long)]
        json: bool,
    },
    /// Attach a chart (from an existing Case or manual date/location) to a brand-new Case
    AttachNew {
        new_title: String,
        #[arg(long)]
        from: Option<String>,
        #[arg(long)]
        chart: Option<String>,
        #[arg(long, default_value = "person")]
        category: String,
        #[arg(long)]
        tags: Vec<String>,
        #[arg(long, default_value = "")]
        summary: String,
        /// Keep the original chart in --from instead of moving it
        #[arg(long)]
        keep_source: bool,
        #[arg(long)]
        json: bool,
    },
    /// View or update designation (self|personal|client|event), alert opt-in, and address/contact info on a chart
    Contact(CaseContactOpts),
    /// Export a chart's contact card + birth info as RFC 6350 vCard (.vcf)
    ExportVcf {
        case_id: String,
        chart_id: String,
        #[arg(long)]
        output: Option<String>,
    },
    /// Edit an existing chart inside a Case (label, date, time, location, coords, house system, zodiac)
    EditChart {
        case_id: String,
        chart_id: String,
        #[arg(long)]
        label: Option<String>,
        /// Date string: YYYY-MM-DD, YYYY-MM, or YYYY
        #[arg(long)]
        date: Option<String>,
        /// Local clock time (HH:MM or HH:MM:SS)
        #[arg(long)]
        time: Option<String>,
        /// EXACT | NOON | SUNRISE | UNKNOWN
        #[arg(long)]
        time_type: Option<String>,
        #[arg(long)]
        location: Option<String>,
        #[arg(long)]
        tz: Option<String>,
        #[arg(long, allow_hyphen_values = true)]
        lat: Option<f64>,
        #[arg(long, allow_hyphen_values = true)]
        lon: Option<f64>,
        #[arg(long)]
        hsys: Option<String>,
        /// Switch chart to sidereal with the given ayanamsa ID (e.g. 1 = Lahiri)
        #[arg(long)]
        sidereal: Option<i32>,
        /// Switch chart back to tropical zodiac
        #[arg(long)]
        tropical: bool,
        #[arg(long)]
        role: Option<String>,
        #[arg(long)]
        designation: Option<String>,
        #[arg(long)]
        pronouns: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Import contacts from a vCard (.vcf) file into PARABOLA Cases
    ImportVcf {
        file: String,
        #[arg(long)]
        designation: Option<String>,
        #[arg(long)]
        attach_case: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

pub fn is_rival_format_path(path: &str) -> bool {
    let lower = path.trim().to_ascii_lowercase();
    [
        ".chd", ".xml", ".json", ".qck", ".aaf", ".as", ".zbs", ".zbf", ".csv", ".tsv", ".sfcht",
        ".html", ".htm",
    ]
    .iter()
    .any(|ext| lower.ends_with(ext))
}

pub fn handle_import_cli(args: ImportArgs) -> RecoveryResult<()> {
    match args.sub {
        ImportSub::Formats { json } => crate::cli_dispatch!(
            &Command::ListImportFormats,
            CommandResult::ImportFormatsResult { formats } => {
                crate::error::print_json_or(json, &formats, |list| {
                    println!("=== Supported Rival & AI Import Formats ({}) ===", list.len());
                    for f in list {
                        println!(
                            "  [{:19}] {:42} ext: {} ({})",
                            f.id, f.name, f.extensions.join(","), f.rival_apps.join(", ")
                        );
                    }
                });
            },
            "Unexpected ListImportFormats result"
        ),
        ImportSub::Preview { file, format, json } => crate::cli_dispatch!(
            &Command::PreviewChartImport {
                file_path: Some(file),
                raw_text: None,
                raw_bytes_base64: None,
                file_name: None,
                format_hint: format,
            },
            ParabolaErrorKind::IoError,
            CommandResult::ImportPreviewResult { batch } => print_preview_batch(&batch, json),
            "Unexpected PreviewChartImport result"
        ),
        ImportSub::Files { files, format, opts } => {
            if files.len() == 1 {
                let cmd = Command::CommitChartImport {
                    file_path: Some(files[0].clone()),
                    raw_text: None,
                    raw_bytes_base64: None,
                    file_name: None,
                    format_hint: format,
                    mode: opts.mode,
                    target_case_id: opts.case,
                    inbox_title: opts.inbox_title,
                    force_save: opts.force_save,
                };
                return crate::cli_dispatch!(
                    &cmd,
                    ParabolaErrorKind::IoError,
                    CommandResult::ImportCommitResult { report } => {
                        crate::error::print_json_or(opts.json, &report, |r| {
                            println!(
                                "Import [{}]: parsed={}, imported={}, skipped={}, mode={}, inbox={:?}",
                                r.format_detected, r.parsed_count, r.imported_count, r.skipped_count, r.mode, r.inbox_case_id
                            );
                        });
                    },
                    "Unexpected CommitChartImport result"
                );
            }

            // Combine multiple files cleanly
            let mut merged_entries = Vec::new();
            let mut warnings = Vec::new();
            let mut formats = Vec::new();
            for f in &files {
                match parse_import_file(f, format.as_deref()) {
                    Ok(b) => {
                        formats.push(b.format_detected);
                        merged_entries.extend(b.entries);
                        warnings.extend(b.warnings);
                    }
                    Err(e) => warnings.push(format!("{f}: {e}")),
                }
            }
            let combined = ParsedImportBatch {
                format_detected: if formats.is_empty() {
                    "multi_file".to_string()
                } else {
                    formats.join("+")
                },
                source_name: format!("{} files", files.len()),
                total_records_seen: merged_entries.len(),
                entries: merged_entries,
                warnings,
            };
            match commit_import_batch(
                &combined,
                &opts.mode,
                opts.case.as_deref(),
                opts.inbox_title.as_deref(),
                opts.force_save,
            ) {
                Ok(report) => {
                    crate::error::print_json_or(opts.json, &report, |r| {
                        println!(
                            "Multi-file import: parsed={}, imported={}, skipped={}",
                            r.parsed_count, r.imported_count, r.skipped_count
                        );
                    });
                    RecoveryResult::Success(())
                }
                Err(reason) => RecoveryResult::Fatal(ParabolaError::new(
                    ParabolaErrorKind::IoError,
                    &reason,
                )),
            }
        }
        ImportSub::Extract {
            text,
            stdin,
            preview_only,
            opts,
        } => {
            let content = if stdin {
                let mut buf = String::new();
                if let Err(e) = std::io::stdin().read_to_string(&mut buf) {
                    return RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::IoError,
                        &e.to_string(),
                    ));
                }
                buf
            } else if let Some(t) = text {
                t
            } else {
                return RecoveryResult::Fatal(ParabolaError::new(
                    ParabolaErrorKind::CalculationError,
                    "Provide --text \"...\" or --stdin",
                ));
            };

            if preview_only {
                let cmd = Command::ExtractChartsFromText {
                    text: content,
                    source_hint: None,
                };
                return crate::cli_dispatch!(
                    &cmd,
                    CommandResult::ImportPreviewResult { batch } => print_preview_batch(&batch, opts.json),
                    "Unexpected ExtractChartsFromText result"
                );
            }

            let cmd = Command::CommitChartImport {
                file_path: None,
                raw_text: Some(content),
                raw_bytes_base64: None,
                file_name: Some("extracted_text.txt".to_string()),
                format_hint: None,
                mode: opts.mode,
                target_case_id: opts.case,
                inbox_title: opts.inbox_title,
                force_save: opts.force_save,
            };
            crate::cli_dispatch!(
                &cmd,
                CommandResult::ImportCommitResult { report } => {
                    crate::error::print_json_or(opts.json, &report, |r| {
                        println!(
                            "Extracted [{}]: parsed={}, imported={}, openedDirectly={}",
                            r.format_detected, r.parsed_count, r.imported_count, r.opened_directly
                        );
                    });
                },
                "Unexpected CommitChartImport result"
            )
        }
    }
}

pub fn handle_case_cli(args: CaseCliArgs) -> RecoveryResult<()> {
    match args.sub {
        CaseSub::List { json } => {
            let cases = list_cases();
            if json {
                println!("{}", serde_json::to_string_pretty(&cases).unwrap_or_default());
            } else {
                for c in cases {
                    println!(
                        "{} | {} ({}, {} charts)",
                        c.id, c.title, c.category, c.chart_count
                    );
                }
            }
            RecoveryResult::Success(())
        }
        CaseSub::Show { case_id, json } => match get_case(&case_id) {
            Some(c) => {
                if json {
                    println!("{}", serde_json::to_string_pretty(&c).unwrap_or_default());
                } else {
                    println!("Case: {} ({})", c.title, c.id);
                    for ch in &c.charts {
                        println!(
                            "  - [{}] {} | {} | {} | {}",
                            ch.id,
                            ch.label,
                            ch.role,
                            ch.date_display,
                            ch.location_name.as_deref().unwrap_or("Houseless")
                        );
                    }
                }
                RecoveryResult::Success(())
            }
            None => RecoveryResult::Fatal(ParabolaError::new(
                ParabolaErrorKind::IoError,
                &format!("Case '{case_id}' not found"),
            )),
        },
        CaseSub::MoveChart {
            from_case,
            chart_id,
            to,
            copy,
            json,
        } => {
            let cmd = Command::MoveCaseChart {
                from_case_id: from_case,
                chart_id,
                to_case_id: to,
                copy,
            };
            crate::cli_dispatch!(
                &cmd,
                ParabolaErrorKind::IoError,
                CommandResult::CaseChartMoved { result } => {
                    crate::error::print_json_or(json, &result, |r| {
                        println!("Chart '{}' -> Case '{}' ({})", r.chart.label, r.target_case.title, r.target_case.id);
                    });
                },
                "Unexpected MoveCaseChart result"
            )
        }
        CaseSub::AttachNew {
            new_title,
            from,
            chart,
            category,
            tags,
            summary,
            keep_source,
            json,
        } => {
            let chart_input = if let (Some(fid), Some(cid)) = (&from, &chart) {
                get_case(fid)
                    .and_then(|c| c.charts.into_iter().find(|ch| ch.id == *cid))
                    .map(|rec| crate::cases::record_to_chart_input(&rec))
                    .unwrap_or_else(|| CaseChartInput {
                        label: new_title.clone(),
                        ..Default::default()
                    })
            } else {
                CaseChartInput {
                    label: new_title.clone(),
                    ..Default::default()
                }
            };

            let cmd = Command::AttachChartToNewCase {
                from_case_id: from,
                chart_id: chart,
                chart: chart_input,
                new_case_title: new_title,
                category,
                tags,
                summary,
                remove_from_source: !keep_source,
            };
            crate::cli_dispatch!(
                &cmd,
                ParabolaErrorKind::IoError,
                CommandResult::CaseDetail { case } => {
                    crate::error::print_json_or(json, &case, |c| {
                        println!("Updated Case '{}' ({}, {} charts)", c.title, c.id, c.charts.len());
                    });
                },
                "Unexpected UpsertCaseChart result"
            )
        }
        CaseSub::EditChart {
            case_id,
            chart_id,
            label,
            date,
            time,
            time_type,
            location,
            tz,
            lat,
            lon,
            hsys,
            sidereal,
            tropical,
            role,
            designation,
            pronouns,
            json,
        } => {
            let existing_rec = match dispatch_intent_traced(&Command::GetCase {
                case_id: case_id.clone(),
            }) {
                CommandResult::CaseDetail { case } => case
                    .charts
                    .into_iter()
                    .find(|c| c.id == chart_id),
                CommandResult::Error { reason } => {
                    return RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::IoError,
                        &reason,
                    ));
                }
                _ => None,
            };
            let Some(rec) = existing_rec else {
                return RecoveryResult::Fatal(ParabolaError::new(
                    ParabolaErrorKind::IoError,
                    &format!("Chart '{chart_id}' not found in case '{case_id}'"),
                ));
            };
            let mut input = crate::cases::record_to_chart_input(&rec);
            input.id = Some(rec.id.clone());

            let time_or_place_changed = date.is_some()
                || time.is_some()
                || time_type.is_some()
                || location.is_some()
                || tz.is_some()
                || lat.is_some()
                || lon.is_some();
            if time_or_place_changed {
                input.jd_ut_override = None;
            }

            if let Some(v) = label { input.label = v; }
            if let Some(d_str) = date {
                let parts: Vec<&str> = d_str.trim().split('-').collect();
                if let Some(y) = parts.first().and_then(|s| s.parse::<i32>().ok()) {
                    input.year = y;
                    input.month = parts.get(1).and_then(|s| s.parse::<u32>().ok());
                    input.day = parts.get(2).and_then(|s| s.parse::<u32>().ok());
                } else {
                    return RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::CalculationError,
                        &format!("Invalid --date '{d_str}'; expected YYYY-MM-DD, YYYY-MM, or YYYY"),
                    ));
                }
            }
            if let Some(t) = time {
                input.time_str = Some(t);
                if time_type.is_none() {
                    input.time_type = "EXACT".to_string();
                }
            }
            if let Some(tt) = time_type {
                input.time_type = tt.trim().to_ascii_uppercase();
            }
            if let Some(loc) = location {
                input.location_name = Some(loc);
                if lat.is_none() && lon.is_none() {
                    input.lat = None;
                    input.lon = None;
                    input.timezone = None;
                }
            }
            if let Some(v) = tz { input.timezone = Some(v); }
            if let Some(v) = lat { input.lat = Some(v); }
            if let Some(v) = lon { input.lon = Some(v); }
            if let Some(v) = hsys { input.hsys = v.trim().to_ascii_uppercase(); }
            if tropical {
                input.sidereal_ayanamsa = None;
                input.sidereal_config = None;
            } else if let Some(aya) = sidereal {
                input.sidereal_ayanamsa = Some(aya);
            }
            if let Some(v) = role { input.role = v.trim().to_ascii_lowercase(); }
            if let Some(v) = designation { input.subject_designation = Some(v); }
            if let Some(v) = pronouns { input.pronouns = Some(v); }

            let cmd = Command::UpsertCaseChart {
                case_id,
                chart: input,
            };
            crate::cli_dispatch!(
                &cmd,
                ParabolaErrorKind::IoError,
                CommandResult::CaseDetail { case } => {
                    crate::error::print_json_or(json, &case, |c| {
                        println!("Updated chart '{}' in Case '{}' ({})", chart_id, c.title, c.id);
                    });
                },
                "Unexpected UpsertCaseChart result"
            )
        }
        CaseSub::Contact(opts) => {
            let has_contact_edits = opts.full_name.is_some()
                || opts.email.is_some()
                || opts.phone.is_some()
                || opts.street.is_some()
                || opts.city.is_some()
                || opts.region.is_some()
                || opts.postal.is_some()
                || opts.country.is_some()
                || opts.org.is_some()
                || opts.website.is_some()
                || opts.notes.is_some()
                || opts.clear;
            let has_any_edit = opts.designation.is_some()
                || opts.alerts.is_some()
                || opts.clear_alerts
                || has_contact_edits;

            if !has_any_edit {
                match get_case(&opts.case_id) {
                    Some(c) => match c.charts.into_iter().find(|ch| ch.id == opts.chart_id) {
                        Some(ch) => {
                            crate::error::print_json_or(opts.json, &ch, |ch| {
                                println!(
                                    "Chart {} ({}) | designation={} | alerts_opt_in={:?}",
                                    ch.label, ch.id, ch.subject_designation, ch.alerts_opt_in
                                );
                                if let Some(ci) = &ch.contact_info {
                                    println!("{}", serde_json::to_string_pretty(ci).unwrap_or_default());
                                } else {
                                    println!("No contact info saved.");
                                }
                            });
                            RecoveryResult::Success(())
                        }
                        None => RecoveryResult::Fatal(ParabolaError::new(
                            ParabolaErrorKind::IoError,
                            &format!("Chart '{}' not found", opts.chart_id),
                        )),
                    },
                    None => RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::IoError,
                        &format!("Case '{}' not found", opts.case_id),
                    )),
                }
            } else {
                let contact_info = if opts.clear {
                    None
                } else if has_contact_edits {
                    let mut cur = get_case(&opts.case_id)
                        .and_then(|c| c.charts.into_iter().find(|ch| ch.id == opts.chart_id))
                        .and_then(|ch| ch.contact_info)
                        .unwrap_or_default();
                    if let Some(v) = opts.full_name { cur.full_name = Some(v); }
                    if let Some(v) = opts.email { cur.email = Some(v); }
                    if let Some(v) = opts.phone { cur.phone = Some(v); }
                    if let Some(v) = opts.street { cur.street_address = Some(v); }
                    if let Some(v) = opts.city { cur.city = Some(v); }
                    if let Some(v) = opts.region { cur.region = Some(v); }
                    if let Some(v) = opts.postal { cur.postal_code = Some(v); }
                    if let Some(v) = opts.country { cur.country = Some(v); }
                    if let Some(v) = opts.org { cur.organization = Some(v); }
                    if let Some(v) = opts.website { cur.website_or_handle = Some(v); }
                    if let Some(v) = opts.notes { cur.notes = Some(v); }
                    Some(cur)
                } else {
                    None
                };

                let cmd = Command::UpdateChartMetadata {
                    case_id: opts.case_id,
                    chart_id: opts.chart_id,
                    subject_designation: opts.designation,
                    alerts_opt_in: opts.alerts,
                    clear_alerts_opt_in: opts.clear_alerts,
                    contact_info,
                    clear_contact_info: opts.clear,
                    prefer_user_defaults: None,
                };
                crate::cli_dispatch!(
                    &cmd,
                    ParabolaErrorKind::IoError,
                    CommandResult::CaseDetail { case } => {
                        crate::error::print_json_or(opts.json, &case, |c| {
                            println!("Updated metadata/contact on Case '{}' ({})", c.title, c.id);
                        });
                    },
                    "Unexpected UpdateChartMetadata result"
                )
            }
        }
        CaseSub::ExportVcf {
            case_id,
            chart_id,
            output,
        } => match dispatch_intent_traced(&Command::ExportChartVCard { case_id, chart_id }) {
            CommandResult::VCardData { vcard, .. } => {
                if let Some(out_path) = output {
                    if let Err(e) = std::fs::write(&out_path, vcard.as_bytes()) {
                        return RecoveryResult::Fatal(ParabolaError::new(
                            ParabolaErrorKind::IoError,
                            &format!("Failed writing '{out_path}': {e}"),
                        ));
                    }
                    println!("Exported vCard to {out_path}");
                } else {
                    print!("{vcard}");
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => RecoveryResult::Fatal(ParabolaError::new(
                ParabolaErrorKind::IoError,
                &reason,
            )),
            other => RecoveryResult::Fatal(ParabolaError::new(
                ParabolaErrorKind::CalculationError,
                &format!("Unexpected result: {other:?}"),
            )),
        },
        CaseSub::ImportVcf {
            file,
            designation,
            attach_case,
            json,
        } => {
            let raw = match std::fs::read_to_string(&file) {
                Ok(s) => s,
                Err(e) => {
                    return RecoveryResult::Fatal(ParabolaError::new(
                        ParabolaErrorKind::IoError,
                        &format!("Failed reading '{file}': {e}"),
                    ));
                }
            };
            crate::cli_dispatch!(
                &Command::ImportContactsVcf {
                    vcf_raw: raw,
                    default_designation: designation,
                    attach_case_id: attach_case,
                },
                ParabolaErrorKind::IoError,
                CommandResult::ImportedCases { cases } => {
                    crate::error::print_json_or(json, &cases, |list| {
                        println!("Imported {} contact case(s):", list.len());
                        for c in list {
                            println!("  - {} ({})", c.title, c.id);
                        }
                    });
                },
                "Unexpected ImportContactsVcf result"
            )
        }
    }
}

fn print_preview_batch(batch: &ParsedImportBatch, json: bool) {
    if json {
        println!("{}", serde_json::to_string_pretty(batch).unwrap_or_default());
    } else {
        println!(
            "=== Preview [{}] {} ({} entries / {} raw) ===",
            batch.format_detected,
            batch.source_name,
            batch.entries.len(),
            batch.total_records_seen
        );
        for (i, d) in batch.entries.iter().enumerate() {
            println!(
                "  #{:02}: {} [{}] | {:04}-{}-{} {} | {}",
                i + 1,
                d.subject_name,
                d.role,
                d.year,
                d.month.map(|m| format!("{m:02}")).unwrap_or_else(|| "??".into()),
                d.day.map(|v| format!("{v:02}")).unwrap_or_else(|| "??".into()),
                d.time_str.as_deref().unwrap_or(&d.time_type),
                d.location_name.as_deref().unwrap_or("Houseless")
            );
        }
    }
}
