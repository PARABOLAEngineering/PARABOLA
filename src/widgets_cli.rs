//! CLI subcommands for PARABOLA's cross-platform OS Widget engine (`parabola widget ...`).
//! Routes all state mutations and evaluations through the Aphelion Intent Bus.

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::widgets::{WidgetConfig, WidgetRenderCardResult, WidgetSnapshot, WidgetTimelineBundle};

#[derive(Args, Debug, Clone)]
pub struct WidgetArgs {
    #[command(subcommand)]
    pub action: WidgetSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum WidgetSubcommand {
    /// List all 11 built-in Vedic/Tropical/Hybrid presets and 26 custom modular slots
    Presets {
        #[arg(long)]
        json: bool,
    },
    /// List saved custom widget configurations in the Vault
    List {
        #[arg(long)]
        json: bool,
    },
    /// Evaluate a preset or saved widget (optionally output Windows Adaptive Card v1.5 or JSON)
    Show {
        /// Preset ID (e.g. daily_panchanga, daily_sky_pulse) or saved widget ID
        id: String,
        /// Reference Julian Date (UT), defaults to current UTC time
        #[arg(long)]
        jd: Option<f64>,
        /// Optional latitude override
        #[arg(long)]
        lat: Option<f64>,
        /// Optional longitude override
        #[arg(long)]
        lon: Option<f64>,
        /// Optional timezone override (e.g. Asia/Kolkata, America/New_York)
        #[arg(long)]
        tz: Option<String>,
        /// Optional Vault Case ID for personal transit/dasha widgets
        #[arg(long)]
        case_id: Option<String>,
        /// Optional Chart ID within the case
        #[arg(long)]
        chart_id: Option<String>,
        /// Size override: lock_inline | lock_circular | lock_rect | small | medium | large
        #[arg(long)]
        size: Option<String>,
        /// Output Windows 11 Adaptive Card v1.5 JSON
        #[arg(long)]
        adaptive_card: bool,
        /// Output full WidgetSnapshot JSON
        #[arg(long)]
        json: bool,
    },
    /// Save a custom widget configuration (modular slots or sandboxed powerglove-v1)
    Save {
        /// Unique widget ID
        #[arg(long)]
        id: String,
        /// Display title
        #[arg(long)]
        title: String,
        /// Tradition: vedic | tropical | hybrid | custom
        #[arg(long, default_value = "hybrid")]
        tradition: String,
        /// Size: lock_inline | lock_circular | lock_rect | small | medium | large
        #[arg(long, default_value = "medium")]
        size: String,
        /// Mode: preset | modular_slots | powerglove (legacy `pscript` also accepted)
        #[arg(long, default_value = "modular_slots")]
        mode: String,
        /// Preset ID base (or "custom")
        #[arg(long, default_value = "custom")]
        preset_id: String,
        /// Comma-separated modular slot IDs (max 6)
        #[arg(long)]
        slots: Option<String>,
        /// Sandboxed powerglove-v1 formula source when mode=powerglove
        #[arg(long = "powerglove", alias = "pscript", value_name = "FORMULA")]
        pscript: Option<String>,
        /// Optional linked Case ID
        #[arg(long)]
        case_id: Option<String>,
        /// Optional privacy mode: sky_only_when_locked | always_allow_natal | sky_only
        #[arg(long, default_value = "sky_only_when_locked")]
        privacy_mode: String,
        #[arg(long)]
        json: bool,
    },
    /// Delete a saved custom widget configuration
    Delete {
        id: String,
        #[arg(long)]
        json: bool,
    },
    /// Generate a 24-hour event-aligned OS widget timeline bundle
    Timeline {
        /// Preset or saved widget ID
        id: String,
        /// Start Julian Date (UT), defaults to now
        #[arg(long)]
        jd: Option<f64>,
        /// Hours ahead (1..=24)
        #[arg(long, default_value_t = 24)]
        hours: u32,
        #[arg(long)]
        json: bool,
    },
    /// Render an offline anti-aliased Share Card PNG (9:16, 1:1, or 16:9)
    ExportCard {
        /// Preset or saved widget ID
        id: String,
        /// Aspect ratio: story_9x16 | square_1x1 | wide_16x9
        #[arg(long, default_value = "story_9x16")]
        aspect: String,
        /// Reference Julian Date (UT)
        #[arg(long)]
        jd: Option<f64>,
        /// Output PNG path
        #[arg(long)]
        out: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

pub fn handle_widget_cli(args: WidgetArgs) -> RecoveryResult<()> {
    match args.action {
        WidgetSubcommand::Presets { json } => {
            match dispatch_intent_traced(&Command::ListWidgetPresets) {
                CommandResult::WidgetPresets { presets, slots } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&serde_json::json!({
                                "presets": presets,
                                "slots": slots
                            }))
                            .unwrap_or_default()
                        );
                    } else {
                        println!("=== PARABOLA OS Widget Presets ({}) ===", presets.len());
                        for p in &presets {
                            println!(
                                "  {:<22} [{:<8}] default={:<6}  {}",
                                p.id, p.tradition, p.default_size, p.title
                            );
                            println!("    {}", p.tagline);
                        }
                        println!("\n=== Custom Modular Slots ({}) ===", slots.len());
                        for s in &slots {
                            println!(
                                "  {:<18} [{:<8} | {:<12}] {}",
                                s.id, s.tradition, s.category, s.label
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response for widget.presets"),
            }
        }
        WidgetSubcommand::List { json } => {
            match dispatch_intent_traced(&Command::ListWidgetConfigs) {
                CommandResult::WidgetConfigs { configs } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&configs).unwrap_or_default()
                        );
                    } else if configs.is_empty() {
                        println!("No custom saved widgets in Vault yet. Use `parabola widget save ...` or Widget Studio.");
                    } else {
                        println!("Saved Widgets ({}):", configs.len());
                        for c in &configs {
                            println!(
                                "  {} ({}) [{} · {} · {}]",
                                c.id, c.title, c.tradition, c.mode, c.size
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response for widget.list"),
            }
        }
        WidgetSubcommand::Show {
            id,
            jd,
            lat,
            lon,
            tz,
            case_id,
            chart_id,
            size,
            adaptive_card,
            json,
        } => {
            let override_cfg = if lat.is_some()
                || lon.is_some()
                || tz.is_some()
                || case_id.is_some()
                || chart_id.is_some()
                || size.is_some()
            {
                let mut base = crate::widgets::resolve_widget_config_in_root(
                    &crate::ui_theme::resolve_vault_root_dir(),
                    &id,
                )
                .unwrap_or_else(|_| WidgetConfig::from_preset("daily_sky_pulse").unwrap());
                if lat.is_some() {
                    base.lat_override = lat;
                }
                if lon.is_some() {
                    base.lon_override = lon;
                }
                if tz.is_some() {
                    base.timezone_override = tz;
                }
                if case_id.is_some() {
                    base.case_id = case_id;
                }
                if chart_id.is_some() {
                    base.chart_id = chart_id;
                }
                if let Some(sz) = size {
                    base.size = sz;
                }
                Some(base)
            } else {
                None
            };

            if adaptive_card {
                match dispatch_intent_traced(&Command::ExportWidgetAdaptiveCard {
                    widget_id: Some(id),
                    config: override_cfg,
                    jd_ut: jd,
                }) {
                    CommandResult::WidgetAdaptiveCard { card, .. } => {
                        println!("{}", serde_json::to_string_pretty(&card).unwrap_or_default());
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => cli_err(reason),
                    _ => cli_err("Unexpected response for widget.adaptive_card"),
                }
            } else {
                match dispatch_intent_traced(&Command::EvaluateWidget {
                    widget_id: Some(id),
                    config: override_cfg,
                    jd_ut: jd,
                }) {
                    CommandResult::WidgetSnapshot { snapshot } => {
                        if json {
                            println!(
                                "{}",
                                serde_json::to_string_pretty(&snapshot).unwrap_or_default()
                            );
                        } else {
                            print_snapshot(&snapshot);
                        }
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => cli_err(reason),
                    _ => cli_err("Unexpected response for widget.eval"),
                }
            }
        }
        WidgetSubcommand::Save {
            id,
            title,
            tradition,
            size,
            mode,
            preset_id,
            slots,
            pscript,
            case_id,
            privacy_mode,
            json,
        } => {
            let mut base = WidgetConfig::from_preset("daily_sky_pulse").unwrap();
            base.id = id;
            base.title = title;
            base.tradition = tradition;
            base.size = size;
            base.mode = mode;
            base.preset_id = preset_id;
            base.slots = slots
                .map(|s| {
                    s.split(',')
                        .map(|x| x.trim().to_string())
                        .filter(|x| !x.is_empty())
                        .collect()
                })
                .unwrap_or_default();
            base.pscript_source = pscript;
            base.case_id = case_id;
            base.privacy_mode = privacy_mode;

            match dispatch_intent_traced(&Command::SaveWidgetConfig { config: base }) {
                CommandResult::WidgetConfigSaved { config } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&config).unwrap_or_default()
                        );
                    } else {
                        println!("Saved widget '{}' ({}) [{} / {}]", config.id, config.title, config.mode, config.size);
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response for widget.save"),
            }
        }
        WidgetSubcommand::Delete { id, json } => {
            match dispatch_intent_traced(&Command::DeleteWidgetConfig { id: id.clone() }) {
                CommandResult::WidgetConfigDeleted { deleted } => {
                    if json {
                        println!("{}", serde_json::json!({ "id": id, "deleted": deleted }));
                    } else if deleted {
                        println!("Deleted widget '{id}'.");
                    } else {
                        println!("Widget '{id}' was not present in Vault.");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response for widget.delete"),
            }
        }
        WidgetSubcommand::Timeline {
            id,
            jd,
            hours,
            json,
        } => match dispatch_intent_traced(&Command::ComputeWidgetTimeline {
            widget_id: Some(id),
            config: None,
            start_jd_ut: jd,
            hours: Some(hours),
        }) {
            CommandResult::WidgetTimeline { bundle } => {
                if json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&bundle).unwrap_or_default()
                    );
                } else {
                    print_timeline(&bundle);
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected response for widget.timeline"),
        },
        WidgetSubcommand::ExportCard {
            id,
            aspect,
            jd,
            out,
            json,
        } => match dispatch_intent_traced(&Command::RenderWidgetShareCard {
            widget_id: Some(id),
            config: None,
            aspect: Some(aspect),
            jd_ut: jd,
            output_path: out,
        }) {
            CommandResult::WidgetCardRendered { card } => {
                if json {
                    println!("{}", serde_json::to_string_pretty(&card).unwrap_or_default());
                } else {
                    print_rendered_card(&card);
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected response for widget.render_card"),
        },
    }
}

fn print_snapshot(s: &WidgetSnapshot) {
    println!("╔══ {} [{} · {}] ══", s.title, s.tradition, s.status_badge);
    println!("║ {}", s.subtitle);
    println!("║ Headline : {}", s.headline);
    if !s.secondary_line.is_empty() {
        println!("║ Detail   : {}", s.secondary_line);
    }
    if !s.tertiary_line.is_empty() {
        println!("║ More     : {}", s.tertiary_line);
    }
    println!("║ Lock Line: {} | Circ: [{}={}]", s.lock_inline_text, s.lock_circular_label, s.lock_circular_value);
    for r in &s.rows {
        if r.detail.is_empty() {
            println!("║   {} {:<16}: {}", r.glyph, r.label, r.value);
        } else {
            println!("║   {} {:<16}: {} ({})", r.glyph, r.label, r.value, r.detail);
        }
    }
    if !s.warnings.is_empty() {
        for w in &s.warnings {
            println!("║ ⚠ {w}");
        }
    }
    println!("╚══ Deep link: {}", s.deep_link_uri);
}

fn print_timeline(b: &WidgetTimelineBundle) {
    println!(
        "Widget Timeline '{}' ({} entries, generated {}):",
        b.widget_id,
        b.entries.len(),
        b.generated_at_utc
    );
    for e in &b.entries {
        println!("  {} | {} — {}", e.local_time_label, e.headline, e.secondary_line);
    }
}

fn print_rendered_card(c: &WidgetRenderCardResult) {
    println!(
        "Rendered {} card ({}x{}), BLAKE3={}, output={:?}",
        c.aspect, c.width, c.height, c.blake3_hex, c.output_path
    );
}
