//! CLI subcommands for Reusable Deep-Time Chart Timeline Scrubber
//! (`parabola timeline ...`).

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::timeline::{AutoTimelineRequest, TimelineSpec, parse_flexible_timeline_date};

#[derive(Args)]
pub struct TimelineArgs {
    #[command(subcommand)]
    pub action: TimelineSubcommand,
}

#[derive(Subcommand)]
pub enum TimelineSubcommand {
    /// Build a reusable timeline manifest (keyframes + chapters) over any time span
    Build {
        #[arg(long, allow_hyphen_values = true)]
        start: String,
        #[arg(long, allow_hyphen_values = true)]
        end: String,
        #[arg(long, allow_hyphen_values = true)]
        lat: Option<f64>,
        #[arg(long, allow_hyphen_values = true)]
        lon: Option<f64>,
        #[arg(long)]
        location: Option<String>,
        #[arg(long, default_value = "W")]
        hsys: String,
        #[arg(long, default_value_t = 129)]
        keyframes: usize,
        #[arg(long)]
        title: Option<String>,
        /// Filter peak activity tracks (e.g. --lens transits,zr_spirit,progressions)
        #[arg(long = "lens")]
        lens: Vec<String>,
        #[arg(long)]
        json: bool,
    },
    /// Evaluate a single instant chart or sky frame inside a timeline context
    Frame {
        #[arg(long, allow_hyphen_values = true)]
        jd: String,
        #[arg(long, allow_hyphen_values = true)]
        lat: Option<f64>,
        #[arg(long, allow_hyphen_values = true)]
        lon: Option<f64>,
        #[arg(long, default_value = "W")]
        hsys: String,
        #[arg(long)]
        json: bool,
    },
    /// Automatically generate a cycle map, rolling transit horizon, year, lunation, decade, century, Saturn Return, or full ephemeris timeline
    Auto {
        /// current_year | lunation_window | decade | century | saturn_return | rolling_transit_window | case_life_span | full_ephemeris
        kind: String,
        #[arg(long, allow_hyphen_values = true)]
        year: Option<i32>,
        #[arg(long)]
        case: Option<String>,
        #[arg(long)]
        chart: Option<String>,
        #[arg(long, allow_hyphen_values = true)]
        jd: Option<String>,
        #[arg(long)]
        span_years: Option<f64>,
        /// Filter peak activity tracks (e.g. --lens transits,zr_spirit,progressions)
        #[arg(long = "lens")]
        lens: Vec<String>,
        #[arg(long)]
        json: bool,
    },
    /// Inspect or configure active personal timeline activity lenses (transits, zr_spirit, zr_fortune, progressions, solar_arc, profections)
    Lenses {
        /// Enable all personal timeline activity lenses simultaneously
        #[arg(long)]
        all: bool,
        /// Explicitly enable one or more comma-separated lenses
        #[arg(long = "enable")]
        enable: Vec<String>,
        /// Toggle a single timeline lens on or off
        #[arg(long)]
        toggle: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

fn split_lens_csv(raw: Vec<String>) -> Vec<String> {
    let mut out = Vec::new();
    for item in raw {
        for part in item.split(',') {
            let clean = part.trim();
            if !clean.is_empty() {
                out.push(clean.to_string());
            }
        }
    }
    out
}

fn print_manifest_tracks(manifest: &crate::timeline::TimelineManifest) {
    if !manifest.activity_tracks.is_empty() {
        println!("Activity Lenses ({}):", manifest.activity_tracks.len());
        for track in &manifest.activity_tracks {
            println!(
                "  * {} [{}] — {} peak markers",
                track.label,
                track.id,
                track.chapters.len()
            );
            for ch in track.chapters.iter().take(4) {
                println!("      - {} | {} {}", ch.display_utc, ch.glyph, ch.title);
            }
        }
    }
}

pub fn handle_timeline_cli(args: TimelineArgs) -> RecoveryResult<()> {
    match args.action {
        TimelineSubcommand::Build {
            start,
            end,
            lat,
            lon,
            location,
            hsys,
            keyframes,
            title,
            lens,
            json,
        } => {
            let jd_start = match parse_flexible_timeline_date(&start) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let jd_end = match parse_flexible_timeline_date(&end) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let has_location = lat.is_some() && lon.is_some();
            let spec = TimelineSpec {
                title,
                jd_start_ut: jd_start,
                jd_end_ut: jd_end,
                has_location,
                lat: lat.unwrap_or(51.4779),
                lon: lon.unwrap_or(-0.0015),
                location_name: location,
                hsys,
                activity_lenses: split_lens_csv(lens),
                keyframe_count: keyframes,
                ..Default::default()
            };
            match dispatch_intent_traced(&Command::BuildTimelineManifest { spec }) {
                CommandResult::TimelineManifestResult { manifest } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&manifest).unwrap_or_default()
                        );
                    } else {
                        println!("=== PARABOLA Timeline Manifest ===");
                        println!(
                            "Range: {}  ->  {}  ({})",
                            manifest.start_display_utc,
                            manifest.end_display_utc,
                            manifest.span_human_label
                        );
                        let marker_label = if manifest.activity_mode == "transits" {
                            "Personal Transits"
                        } else {
                            "Chapters"
                        };
                        println!(
                            "Mode:  {} | Keyframes: {} | {}: {}",
                            if manifest.spec.has_location {
                                format!("Location ({:.2}°, {:.2}°)", manifest.spec.lat, manifest.spec.lon)
                            } else {
                                "General Planetary Sky (Houseless)".to_string()
                            },
                            manifest.keyframes.len(),
                            marker_label,
                            manifest.chapters.len()
                        );
                        for ch in manifest.chapters.iter().take(12) {
                            println!("  - {} | {} {}", ch.display_utc, ch.glyph, ch.title);
                        }
                        print_manifest_tracks(&manifest);
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response building timeline"),
            }
        }

        TimelineSubcommand::Frame {
            jd,
            lat,
            lon,
            hsys,
            json,
        } => {
            let target_jd = match parse_flexible_timeline_date(&jd) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let spec = TimelineSpec {
                jd_start_ut: target_jd - 0.5,
                jd_end_ut: target_jd + 0.5,
                has_location: lat.is_some() && lon.is_some(),
                lat: lat.unwrap_or(51.4779),
                lon: lon.unwrap_or(-0.0015),
                hsys,
                ..Default::default()
            };
            match dispatch_intent_traced(&Command::EvaluateTimelineFrame {
                spec,
                jd_ut: target_jd,
            }) {
                CommandResult::TimelineFrameResult { frame } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&frame).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "{} (JD {:.5}) | {} | {}",
                            frame.display_utc,
                            frame.jd_ut,
                            frame.location_name,
                            frame.moon_phase_name
                        );
                        for p in &frame.planets {
                            let rx = if p.is_retrograde { " Rx" } else { "" };
                            println!(
                                "  {:<11} {:02}°{:02}'{:02}\" {}{}",
                                p.name, p.deg, p.min, p.sec, p.sign_name, rx
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response evaluating timeline frame"),
            }
        }

        TimelineSubcommand::Auto {
            kind,
            year,
            case,
            chart,
            jd,
            span_years,
            lens,
            json,
        } => {
            let center_jd_ut = match jd {
                Some(raw) => match parse_flexible_timeline_date(&raw) {
                    Ok(v) => Some(v),
                    Err(e) => return cli_err(e),
                },
                None => None,
            };
            let request = AutoTimelineRequest {
                kind,
                year,
                center_jd_ut,
                case_id: case,
                chart_id: chart,
                span_years,
                activity_lenses: split_lens_csv(lens),
                ..Default::default()
            };
            match dispatch_intent_traced(&Command::GenerateAutoTimeline { request }) {
                CommandResult::TimelineManifestResult { manifest } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&manifest).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Auto Timeline: {} ({} -> {}, {})",
                            manifest.spec.title.as_deref().unwrap_or("Timeline"),
                            manifest.start_display_utc,
                            manifest.end_display_utc,
                            manifest.span_human_label
                        );
                        let marker_label = if manifest.activity_mode == "transits" {
                            "Personal Transits"
                        } else {
                            "Chapters"
                        };
                        println!(
                            "Keyframes: {} | {}: {}",
                            manifest.keyframes.len(),
                            marker_label,
                            manifest.chapters.len()
                        );
                        for ch in manifest.chapters.iter().take(12) {
                            println!("  - {} | {} {}", ch.display_utc, ch.glyph, ch.title);
                        }
                        print_manifest_tracks(&manifest);
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response generating auto timeline"),
            }
        }
        TimelineSubcommand::Lenses {
            all,
            enable,
            toggle,
            json,
        } => {
            let current_prefs = match dispatch_intent_traced(&Command::GetUiPreferences) {
                CommandResult::UiPreferences { preferences } => preferences.timeline_lenses,
                CommandResult::Error { reason } => return cli_err(reason),
                _ => return cli_err("Unexpected response loading timeline lenses"),
            };
            let explicit_enable = split_lens_csv(enable);
            let final_lenses = if all || !explicit_enable.is_empty() || toggle.is_some() {
                let mut next: Vec<String> = if all {
                    crate::ui_theme::ALL_TIMELINE_LENSES
                        .iter()
                        .map(|s| (*s).to_string())
                        .collect()
                } else if !explicit_enable.is_empty() {
                    explicit_enable
                } else {
                    current_prefs.enabled_lenses.clone()
                };
                if let Some(tog_raw) = toggle
                    && let Some(norm) = crate::ui_theme::normalize_timeline_lens_id(&tog_raw)
                {
                    if next.iter().any(|x| x == &norm) {
                        next.retain(|x| x != &norm);
                    } else {
                        next.push(norm);
                    }
                }
                match dispatch_intent_traced(&Command::SetTimelineLenses {
                    enabled_lenses: next,
                }) {
                    CommandResult::UiPreferences { preferences } => {
                        preferences.timeline_lenses
                    }
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected response updating timeline lenses"),
                }
            } else {
                current_prefs
            };

            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&serde_json::json!({
                        "availableLenses": crate::ui_theme::ALL_TIMELINE_LENSES,
                        "preferences": final_lenses,
                    }))
                    .unwrap_or_default()
                );
            } else {
                println!("=== Personal Timeline Peak Activity Lenses ===");
                for id in crate::ui_theme::ALL_TIMELINE_LENSES {
                    let active = final_lenses.enabled_lenses.iter().any(|x| x == id);
                    println!(" [{}] {id}", if active { "*" } else { " " });
                }
            }
            RecoveryResult::Success(())
        }
    }
}
