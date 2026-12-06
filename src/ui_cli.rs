//! CLI subcommands for PARABOLA Theme Management & Screen-Reader Accessibility
//! (`parabola theme ...`, `parabola a11y ...`).

use std::fs;

use clap::{Args, Subcommand};

use crate::accessibility::NarrationVerbosity;
use crate::cli_dispatch as ui_dispatch;
use crate::error::{RecoveryResult, cli_err, print_json_or};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::patterns::current_utc_jd;

#[derive(Args)]
pub struct ThemeArgs {
    #[command(subcommand)]
    pub action: ThemeSubcommand,
}

#[derive(Subcommand)]
pub enum ThemeSubcommand {
    /// List all built-in (Apple, Colorblind, AAA, Obsidian) and custom themes
    List {
        #[arg(long)]
        json: bool,
    },
    /// Activate a built-in or custom theme by ID (e.g. cupertino_dark, colorblind_okabe_ito)
    Set {
        theme_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Audit WCAG 2.1 contrast ratios for a theme ID or active theme
    Audit {
        theme_id: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Export a theme as portable JSON
    Export {
        theme_id: Option<String>,
        #[arg(long)]
        output: Option<String>,
    },
    /// Import a custom theme JSON file
    Import {
        file: String,
        #[arg(long)]
        activate: bool,
    },
    /// Delete a custom theme by ID
    Delete {
        theme_id: String,
    },
    /// Configure custom chart wallpaper and frosted-glass wheel blur
    Wallpaper {
        /// Built-in preset (none | deep_sky | galactic_center | lunar_eclipse | solar_eclipse | saturn | earth_orbit | midnight_aurora)
        #[arg(long)]
        preset: Option<String>,
        /// Custom wallpaper image file path (.jpg/.png/.webp)
        #[arg(long)]
        file: Option<String>,
        /// Enable/disable frosted glass blur behind chart wheel
        #[arg(long)]
        frosted: Option<bool>,
        /// Frosted blur radius sigma (0..28)
        #[arg(long)]
        blur: Option<f64>,
        /// Translucent wheel interior tint opacity (0.25..0.96)
        #[arg(long)]
        opacity: Option<f64>,
        /// Wallpaper dimming overlay opacity (0.0..0.85)
        #[arg(long)]
        dim: Option<f64>,
        #[arg(long)]
        json: bool,
    },
    /// Customise planet glyphs, colours and dynamic Sun/Moon rendering
    Glyphs {
        /// Glyph pack: classic (Unicode), emoji, or emoji_paired (tinted classic + emoji)
        #[arg(long)]
        pack: Option<String>,
        /// Enable/disable phase-aware Moon and horizon-aware Sun glyphs
        #[arg(long)]
        dynamic: Option<bool>,
        /// Body name to edit (Sun, Moon, Mercury, Chiron, ...)
        #[arg(long)]
        body: Option<String>,
        /// Custom Unicode/emoji glyph text (empty string clears)
        #[arg(long)]
        text: Option<String>,
        /// Hex colour (#RRGGBB); "theme"/"none" restores the theme colour
        #[arg(long)]
        color: Option<String>,
        /// Import PNG/JPG/WebP/SVG artwork for --body
        #[arg(long)]
        image: Option<String>,
        /// Remove every override for --body
        #[arg(long)]
        reset: bool,
        #[arg(long)]
        json: bool,
    },
}

#[derive(Args)]
pub struct A11yArgs {
    #[command(subcommand)]
    pub action: A11ySubcommand,
}

#[derive(Subcommand)]
pub enum A11ySubcommand {
    /// Show current screen-reader and accessibility preferences
    Status {
        #[arg(long)]
        json: bool,
    },
    /// Configure screen-reader and accessibility preferences
    Set {
        #[arg(long)]
        screen_reader: Option<bool>,
        #[arg(long)]
        verbosity: Option<String>,
        #[arg(long)]
        clock_face: Option<bool>,
        #[arg(long)]
        announce_winding: Option<bool>,
        #[arg(long)]
        reduce_motion: Option<bool>,
        #[arg(long)]
        text_scale: Option<f64>,
        #[arg(long)]
        aspect_patterns: Option<bool>,
    },
    /// Inspect or toggle Developer Options & release feature gates
    Dev {
        #[arg(long)]
        enabled: Option<bool>,
        #[arg(long)]
        json: bool,
    },
    /// Generate a natural spoken astrological narration for a chart or epoch
    Narrate {
        #[arg(long)]
        jd: Option<f64>,
        #[arg(long, allow_hyphen_values = true, default_value_t = 51.4779)]
        lat: f64,
        #[arg(long, allow_hyphen_values = true, default_value_t = -0.0015)]
        lon: f64,
        #[arg(long, default_value = "W")]
        hsys: String,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        case: Option<String>,
        #[arg(long)]
        chart: Option<String>,
        #[arg(long, default_value = "standard")]
        verbosity: String,
        #[arg(long, default_value_t = true)]
        clock_face: bool,
        #[arg(long)]
        json: bool,
    },
}

fn parse_verbosity(raw: &str) -> Result<NarrationVerbosity, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "concise" | "short" | "brief" => Ok(NarrationVerbosity::Concise),
        "standard" | "normal" | "default" => Ok(NarrationVerbosity::Standard),
        "detailed" | "full" | "verbose" => Ok(NarrationVerbosity::Detailed),
        other => Err(format!(
            "Unknown verbosity '{other}' (expected concise, standard, or detailed)"
        )),
    }
}

pub fn handle_theme_cli(args: ThemeArgs) -> RecoveryResult<()> {
    match args.action {
        ThemeSubcommand::List { json } => {
            let CommandResult::UiPreferences { preferences } =
                dispatch_intent_traced(&Command::GetUiPreferences)
            else {
                return cli_err("Unexpected response loading UI preferences");
            };
            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&preferences).unwrap_or_default()
                );
                return RecoveryResult::Success(());
            }
            println!(
                "=== PARABOLA Themes (Active: {}) ===",
                preferences.active_theme_id
            );
            for t in &preferences.themes {
                let mark = if t.id == preferences.active_theme_id {
                    "*"
                } else {
                    " "
                };
                let cb = if t.is_colorblind_safe { " [Colorblind]" } else { "" };
                let dash = if t.use_aspect_dash_patterns {
                    " [DashPatterns]"
                } else {
                    ""
                };
                let mode = if t.is_dark { "Dark" } else { "Light" };
                let kind = if t.is_builtin { "Builtin" } else { "Custom" };
                println!(
                    " [{mark}] {:22} | {} ({mode}, {kind}){cb}{dash} — {}",
                    t.id, t.name, t.subtitle
                );
            }
            RecoveryResult::Success(())
        }
        ThemeSubcommand::Set { theme_id, json } => ui_dispatch!(
            &Command::SetActiveTheme { theme_id },
            CommandResult::UiPreferences { preferences } => {
                if json {
                    println!("{}", serde_json::to_string_pretty(&preferences).unwrap_or_default());
                } else {
                    println!(
                        "Active theme set to '{}' ({}) [WCAG AA={}, AAA={}]",
                        preferences.active_theme.name,
                        preferences.active_theme_id,
                        preferences.contrast.wcag_aa_normal,
                        preferences.contrast.wcag_aaa_normal
                    );
                }
            },
            "Unexpected response setting theme"
        ),
        ThemeSubcommand::Audit { theme_id, json } => {
            let CommandResult::UiPreferences { preferences } =
                dispatch_intent_traced(&Command::GetUiPreferences)
            else {
                return cli_err("Unexpected response loading UI preferences");
            };
            let target_id = theme_id.unwrap_or_else(|| preferences.active_theme_id.clone());
            let Some(theme) = preferences.themes.into_iter().find(|t| t.id == target_id) else {
                return cli_err(format!("Theme '{target_id}' not found"));
            };
            ui_dispatch!(
                &Command::AuditThemeContrast { theme },
                CommandResult::ThemeContrast { report } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&report).unwrap_or_default());
                    } else {
                        println!(
                            "WCAG 2.1 Contrast Audit ({}):\n  Text/Bg: {:.2}:1 | Text/Surface: {:.2}:1 | Muted/Surface: {:.2}:1 | Primary/Surface: {:.2}:1\n  AA Normal: {} | AAA Normal: {}",
                            report.theme_id,
                            report.text_on_background,
                            report.text_on_surface,
                            report.muted_on_surface,
                            report.primary_on_surface,
                            report.wcag_aa_normal,
                            report.wcag_aaa_normal
                        );
                        for w in &report.warnings {
                            println!("  Warning: {w}");
                        }
                    }
                },
                "Unexpected audit result"
            )
        }
        ThemeSubcommand::Export { theme_id, output } => {
            ui_dispatch!(
                &Command::GetUiPreferences,
                CommandResult::UiPreferences { preferences } => {
                    let target_id = theme_id.unwrap_or_else(|| preferences.active_theme_id.clone());
                    let Some(theme) = preferences.themes.into_iter().find(|t| t.id == target_id) else {
                        return cli_err(format!("Theme '{target_id}' not found"));
                    };
                    let json = serde_json::to_string_pretty(&theme).unwrap_or_default();
                    if let Some(out_path) = output {
                        if let Err(e) = fs::write(&out_path, &json) {
                            return cli_err(format!("Failed writing {out_path}: {e}"));
                        }
                        println!("Exported theme '{target_id}' to {out_path}");
                    } else {
                        println!("{json}");
                    }
                },
                "Unexpected response loading UI preferences"
            )
        }
        ThemeSubcommand::Import { file, activate } => {
            let raw_json = match fs::read_to_string(&file) {
                Ok(s) => s,
                Err(e) => return cli_err(format!("Could not read theme file '{file}': {e}")),
            };
            ui_dispatch!(
                &Command::ImportThemeJson { raw_json, activate },
                CommandResult::UiPreferences { preferences } => println!(
                    "Imported custom theme (total custom: {}, active: {})",
                    preferences.custom_themes.len(),
                    preferences.active_theme_id
                ),
                "Unexpected import result"
            )
        }
        ThemeSubcommand::Delete { theme_id } => ui_dispatch!(
            &Command::DeleteCustomTheme { theme_id },
            CommandResult::UiPreferences { preferences } => println!(
                "Deleted custom theme. Active theme: {}",
                preferences.active_theme_id
            ),
            "Unexpected delete result"
        ),
        ThemeSubcommand::Wallpaper {
            preset,
            file,
            frosted,
            blur,
            opacity,
            dim,
            json,
        } => {
            let CommandResult::UiPreferences { mut preferences } =
                dispatch_intent_traced(&Command::GetUiPreferences)
            else {
                return cli_err("Unexpected response loading UI preferences");
            };

            if let Some(src_path) = file {
                match dispatch_intent_traced(&Command::ImportChartWallpaper {
                    source_path: src_path,
                    label: None,
                }) {
                    CommandResult::UiPreferences { preferences: p } => preferences = p,
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected wallpaper import result"),
                }
            }

            let mut app = preferences.chart_appearance.clone();
            if let Some(p_id) = preset {
                let norm = p_id.trim().to_ascii_lowercase();
                if norm == "none" {
                    app.wallpaper_kind = "none".to_string();
                    app.wallpaper_preset_id = "none".to_string();
                } else {
                    app.wallpaper_kind = "preset".to_string();
                    app.wallpaper_preset_id = norm;
                }
            }
            if let Some(f) = frosted { app.wheel_frosted_glass = f; }
            if let Some(b) = blur { app.wheel_blur_sigma = b; }
            if let Some(o) = opacity { app.wheel_glass_opacity = o; }
            if let Some(d) = dim { app.wallpaper_dim = d; }

            ui_dispatch!(
                &Command::SetChartAppearance { appearance: app },
                CommandResult::UiPreferences { preferences: final_prefs } => {
                    print_json_or(json, &final_prefs.chart_appearance, |ca| {
                        println!(
                            "Chart wallpaper: kind={}, preset={}, frosted={}, blur={:.1}, opacity={:.2}, dim={:.2}",
                            ca.wallpaper_kind,
                            ca.wallpaper_preset_id,
                            ca.wheel_frosted_glass,
                            ca.wheel_blur_sigma,
                            ca.wheel_glass_opacity,
                            ca.wallpaper_dim
                        );
                    });
                },
                "Unexpected response saving chart wallpaper settings"
            )
        }
        ThemeSubcommand::Glyphs {
            pack,
            dynamic,
            body,
            text,
            color,
            image,
            reset,
            json,
        } => {
            let CommandResult::UiPreferences { mut preferences } =
                dispatch_intent_traced(&Command::GetUiPreferences)
            else {
                return cli_err("Unexpected response loading UI preferences");
            };
            let body_key = body
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(|s| s.to_ascii_lowercase());

            if let Some(src_path) = image {
                let Some(body) = body_key.clone() else {
                    return cli_err("--image requires --body (e.g. --body Sun)");
                };
                match dispatch_intent_traced(&Command::ImportGlyphImage {
                    source_path: src_path,
                    body,
                    label: None,
                }) {
                    CommandResult::UiPreferences { preferences: p } => preferences = p,
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected glyph import result"),
                }
            } else {
                let mut glyphs = preferences.chart_appearance.glyphs.clone();
                if let Some(p) = pack {
                    glyphs.pack = crate::ui_theme::normalize_glyph_pack(&p);
                }
                if let Some(v) = dynamic {
                    glyphs.dynamic_sun_moon = v;
                }
                if reset {
                    match body_key.as_deref() {
                        Some(b) => glyphs
                            .overrides
                            .retain(|o| !o.body.eq_ignore_ascii_case(b)),
                        None => glyphs.overrides.clear(),
                    }
                } else if let Some(b) = body_key.as_deref() {
                    if text.is_some() || color.is_some() {
                        let mut ov = glyphs
                            .overrides
                            .iter()
                            .find(|o| o.body.eq_ignore_ascii_case(b))
                            .cloned()
                            .unwrap_or_default();
                        ov.body = b.to_string();
                        if let Some(t) = &text {
                            ov.text = if t.trim().is_empty() {
                                None
                            } else {
                                Some(t.trim().to_string())
                            };
                        }
                        if let Some(c) = &color {
                            let norm = c.trim().to_ascii_lowercase();
                            ov.color = if matches!(norm.as_str(), "theme" | "none" | "clear")
                            {
                                None
                            } else {
                                Some(c.trim().to_string())
                            };
                        }
                        if let Some(existing) =
                            glyphs.overrides.iter_mut().find(|o| o.body.eq_ignore_ascii_case(b))
                        {
                            *existing = ov;
                        } else {
                            glyphs.overrides.push(ov);
                        }
                    } else if !reset {
                        return cli_err(
                            "--body requires --text, --color, --image or --reset",
                        );
                    }
                }

                match dispatch_intent_traced(&Command::SetGlyphPreferences {
                    glyphs: glyphs.sanitized(),
                }) {
                    CommandResult::UiPreferences { preferences: p } => preferences = p,
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected glyph preference result"),
                }
            }

            let glyphs = &preferences.chart_appearance.glyphs;
            print_json_or(json, glyphs, |g| {
                println!(
                    "Planet glyphs: pack={}, dynamic_sun_moon={}, overrides={}",
                    g.pack,
                    g.dynamic_sun_moon,
                    g.overrides.len()
                );
                for ov in &g.overrides {
                    println!(
                        "  {:<12} text={} asset={} color={}",
                        ov.body,
                        ov.text.as_deref().unwrap_or("-"),
                        ov.asset.as_deref().unwrap_or("-"),
                        ov.color.as_deref().unwrap_or("theme"),
                    );
                }
            });
            RecoveryResult::Success(())
        }
    }
}

pub fn handle_a11y_cli(args: A11yArgs) -> RecoveryResult<()> {
    match args.action {
        A11ySubcommand::Status { json } => ui_dispatch!(
            &Command::GetUiPreferences,
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.accessibility, |a| {
                    println!("=== PARABOLA Screen Reader & Accessibility ===");
                    println!("  Screen Reader Optimized   : {}", a.screen_reader_optimized);
                    println!("  Narration Verbosity       : {:?}", a.verbosity);
                    println!("  Clock-Face Wheel Nav      : {}", a.clock_face_wheel_navigation);
                    println!("  Announce Time Winding     : {}", a.announce_time_winding);
                    println!("  Reduce Motion             : {}", a.reduce_motion);
                    println!("  Text Scale                : {:.2}x", a.large_text_scale);
                    println!("  Aspect Dash Geometry      : {}", a.always_show_aspect_patterns);
                });
            },
            "Unexpected response reading preferences"
        ),
        A11ySubcommand::Set {
            screen_reader,
            verbosity,
            clock_face,
            announce_winding,
            reduce_motion,
            text_scale,
            aspect_patterns,
        } => {
            let CommandResult::UiPreferences { preferences } =
                dispatch_intent_traced(&Command::GetUiPreferences)
            else {
                return cli_err("Unexpected response reading preferences");
            };
            let mut next = preferences.accessibility;
            if let Some(v) = screen_reader {
                next.screen_reader_optimized = v;
            }
            if let Some(v) = verbosity {
                next.verbosity = match parse_verbosity(&v) {
                    Ok(parsed) => parsed,
                    Err(e) => return cli_err(e),
                };
            }
            if let Some(v) = clock_face {
                next.clock_face_wheel_navigation = v;
            }
            if let Some(v) = announce_winding {
                next.announce_time_winding = v;
            }
            if let Some(v) = reduce_motion {
                next.reduce_motion = v;
            }
            if let Some(v) = text_scale {
                next.large_text_scale = v;
            }
            if let Some(v) = aspect_patterns {
                next.always_show_aspect_patterns = v;
            }
            ui_dispatch!(
                &Command::SetAccessibilityPreferences { preferences: next },
                CommandResult::UiPreferences { preferences } => println!(
                    "{}",
                    serde_json::to_string_pretty(&preferences.accessibility).unwrap_or_default()
                ),
                "Unexpected response saving accessibility preferences"
            )
        }
        A11ySubcommand::Dev { enabled, json } => {
            let cmd = match enabled {
                Some(flag) => Command::SetDeveloperOptions { enabled: flag },
                None => Command::GetUiPreferences,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::UiPreferences { preferences } => {
                    if json {
                        let out = serde_json::json!({
                            "developer": preferences.developer,
                            "featureGates": preferences.feature_gates,
                        });
                        println!("{}", serde_json::to_string_pretty(&out).unwrap_or_default());
                    } else {
                        println!(
                            "Developer Options: {}",
                            if preferences.developer.developer_options_enabled { "ON" } else { "OFF" }
                        );
                        println!(
                            "Feature Gates: casting={}, knowledge_library={}, developer_tools={}",
                            preferences.feature_gates.casting_enabled,
                            preferences.feature_gates.knowledge_library_enabled,
                            preferences.feature_gates.developer_tools_enabled
                        );
                    }
                },
                "Unexpected response handling developer options"
            )
        }
        A11ySubcommand::Narrate {
            jd,
            lat,
            lon,
            hsys,
            title,
            case,
            chart,
            verbosity,
            clock_face,
            json,
        } => {
            let parsed_verb = match parse_verbosity(&verbosity) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let cmd = if let Some(case_id) = case {
                Command::NarrateCaseChart {
                    case_id,
                    chart_id: chart,
                    verbosity: Some(parsed_verb),
                }
            } else {
                Command::NarrateChart {
                    jd_ut: jd.unwrap_or_else(current_utc_jd),
                    lat,
                    lon,
                    hsys,
                    chart_title: title,
                    verbosity: Some(parsed_verb),
                    clock_face: Some(clock_face),
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                }
            };
            ui_dispatch!(
                &cmd,
                CommandResult::ChartNarration { narration } => {
                    print_json_or(json, &narration, |n| println!("{}", n.full_spoken_script));
                },
                "Unexpected narration result"
            )
        }
    }
}

#[derive(Args)]
pub struct DefaultsArgs {
    #[command(subcommand)]
    pub action: DefaultsSubcommand,
}

#[derive(Subcommand)]
pub enum DefaultsSubcommand {
    /// Show current default chart calculation and wheel rendering settings
    Show {
        #[arg(long)]
        json: bool,
    },
    /// List curated tradition & astronomy archetype presets
    Presets {
        #[arg(long)]
        json: bool,
    },
    /// Apply a built-in chart settings preset by ID
    Preset {
        preset_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Update one or more default chart settings (standard & odd options)
    Set(DefaultsSetOpts),
    /// Reset all chart defaults back to PARABOLA Standard
    Reset {
        #[arg(long)]
        json: bool,
    },
}

#[derive(Args, Debug, Clone)]
pub struct DefaultsSetOpts {
    #[arg(long)]
    pub hsys: Option<String>,
    #[arg(long)]
    pub zodiac: Option<String>,
    #[arg(long)]
    pub ayanamsa: Option<i32>,
    #[arg(long)]
    pub sidereal_preset: Option<String>,
    #[arg(long)]
    pub offset: Option<f64>,
    #[arg(long)]
    pub center: Option<String>,
    #[arg(long)]
    pub elevation: Option<f64>,
    #[arg(long)]
    pub position_mode: Option<String>,
    #[arg(long)]
    pub plane: Option<String>,
    #[arg(long)]
    pub nutation: Option<bool>,
    #[arg(long)]
    pub harmonic: Option<u16>,
    #[arg(long)]
    pub parallax_moon: Option<bool>,
    #[arg(long)]
    pub body_preset: Option<String>,
    #[arg(long)]
    pub node_type: Option<String>,
    #[arg(long)]
    pub south_node: Option<bool>,
    #[arg(long)]
    pub lilith: Option<String>,
    #[arg(long)]
    pub asteroids: Option<bool>,
    #[arg(long)]
    pub pholus: Option<bool>,
    #[arg(long)]
    pub selena: Option<bool>,
    #[arg(long)]
    pub uranian: Option<bool>,
    #[arg(long)]
    pub aspects: Option<String>,
    #[arg(long)]
    pub orb_profile: Option<String>,
    #[arg(long)]
    pub orb_scale: Option<f64>,
    #[arg(long)]
    pub applying_only: Option<bool>,
    #[arg(long)]
    pub declinations: Option<bool>,
    #[arg(long)]
    pub declination_orb: Option<f64>,
    #[arg(long)]
    pub lots: Option<String>,
    #[arg(long)]
    pub sect: Option<String>,
    #[arg(long)]
    pub dignity: Option<String>,
    #[arg(long)]
    pub allow_modern_master: Option<bool>,
    #[arg(long)]
    pub firdaria_night: Option<String>,
    #[arg(long)]
    pub wheel_orientation: Option<String>,
    #[arg(long)]
    pub wheel_rotation: Option<f64>,
    #[arg(long)]
    pub wheel_direction: Option<String>,
    #[arg(long)]
    pub deg_precision: Option<String>,
    #[arg(long)]
    pub ring_style: Option<String>,
    #[arg(long)]
    pub spread: Option<f64>,
    #[arg(long)]
    pub retrograde_badge: Option<bool>,
    #[arg(long)]
    pub oob_badge: Option<bool>,
    #[arg(long)]
    pub time_precision: Option<String>,
    #[arg(long)]
    pub timeline_span: Option<String>,
    #[arg(long)]
    pub varga: Option<String>,
    #[arg(long)]
    pub json: bool,
}

#[derive(Args)]
pub struct ProfileArgs {
    #[command(subcommand)]
    pub action: ProfileSubcommand,
}

#[derive(Subcommand)]
pub enum ProfileSubcommand {
    /// Show the current Investigator Profile
    Show {
        #[arg(long)]
        json: bool,
    },
    /// Update Investigator Profile metadata
    Set {
        #[arg(long)]
        name: Option<String>,
        #[arg(long)]
        handle: Option<String>,
        #[arg(long)]
        pronouns: Option<String>,
        #[arg(long)]
        tradition: Option<String>,
        #[arg(long)]
        bio: Option<String>,
        #[arg(long)]
        case_id: Option<String>,
        /// Default UI & Knowledgebase language code (e.g. en, es, fr, ja, el, ru, ar, pt_BR, hi, bn, mr, zh_Hans, zh_Hant, ko)
        #[arg(long)]
        language: Option<String>,
        /// Optional second language for quick UI/KB toggle (pass "none" to clear)
        #[arg(long)]
        secondary_language: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Toggle between primary and secondary language configured on Investigator Profile
    ToggleLanguage {
        #[arg(long)]
        json: bool,
    },
    /// Create personal Investigator Profile and natal case in one step
    Init(ProfileInitOpts),
    /// Mark the first-open Investigator prompt as completed/dismissed
    DismissPrompt {
        #[arg(long)]
        json: bool,
    },
    /// First-install welcome tour state (mark seen, or reset to replay it)
    Welcome {
        /// Mark the welcome tour as seen/dismissed
        #[arg(long)]
        complete: bool,
        /// Reset so the tour shows again on the next launch
        #[arg(long)]
        reset: bool,
        #[arg(long)]
        json: bool,
    },
}

#[derive(Args, Debug, Clone)]
pub struct ProfileInitOpts {
    #[arg(long)]
    pub name: String,
    #[arg(long)]
    pub date: Option<String>,
    #[arg(long)]
    pub time: Option<String>,
    #[arg(long)]
    pub location: Option<String>,
    #[arg(long)]
    pub handle: Option<String>,
    #[arg(long)]
    pub pronouns: Option<String>,
    #[arg(long, default_value = "eclectic")]
    pub tradition: String,
    #[arg(long)]
    pub bio: Option<String>,
    #[arg(long)]
    pub hsys: Option<String>,
    #[arg(long)]
    pub zodiac: Option<String>,
    #[arg(long)]
    pub ayanamsa: Option<i32>,
    #[arg(long)]
    pub json: bool,
}

fn print_chart_defaults_summary(s: &crate::ui_theme::DefaultChartSettings) {
    println!(
        "Houses: {} | Zodiac: {} (Ayanamsa: {:?}, Preset: {}, Offset: {:+.2}°) | Harmonic: H{}",
        s.house_system, s.zodiac_mode, s.sidereal_ayanamsa, s.sidereal_preset, s.custom_zodiac_offset_deg, s.harmonic_number
    );
    println!(
        "Frame: {} (elev {:.0}m) | Pos: {} | Plane: {} | Nutation: {} | Moon Parallax: {}",
        s.coordinate_center, s.observer_elevation_m, s.position_mode, s.plane_mode, s.nutation_enabled, s.parallax_moon_correction
    );
    println!(
        "Bodies: {} ({} effective) | Node: {} (S.Node: {}) | Lilith: {} | Asteroids: {} | Pholus: {} | Selena: {} | TNPs: {}",
        s.body_preset,
        s.effective_body_ids().len(),
        s.node_type,
        s.include_south_node,
        s.lilith_type,
        s.include_major_asteroids,
        s.include_pholus,
        s.include_white_moon_selena,
        s.include_uranian_tnps
    );
    println!(
        "Aspects: {} | Orbs: {} (x{:.2}, ApplyingOnly: {}) | Declinations: {} (±{:.1}°)",
        s.aspect_set, s.orb_profile, s.orb_scale, s.applying_only_aspects, s.include_declination_aspects, s.declination_orb_deg
    );
    println!(
        "Doctrines: Lots={} | Sect={} | Dignities={} | ModernMasterOuters={} | FirdariaNight={}",
        s.lot_polarity_mode, s.sect_day_boundary, s.dignity_tradition, s.allow_modern_master_of_nativity, s.firdaria_night_rule
    );
    println!(
        "Wheel: orient={} (+{:.0}°, {}) | Ring={} | DegFmt={} | Spread={:.1}° | RxBadge={} | OobBadge={} | Varga={}",
        s.wheel_orientation, s.wheel_rotation_offset_deg, s.wheel_direction, s.zodiac_ring_style, s.degree_label_precision, s.planet_glyph_spread_deg, s.show_retrograde_badge, s.show_oob_badge, s.varga_division
    );
}

pub fn handle_defaults_cli(args: DefaultsArgs) -> RecoveryResult<()> {
    match args.action {
        DefaultsSubcommand::Show { json } => ui_dispatch!(
            &Command::GetDefaultChartSettings,
            CommandResult::DefaultChartSettingsResult { settings, presets } => {
                if json {
                    let out = serde_json::json!({ "settings": settings, "presets": presets });
                    println!("{}", serde_json::to_string_pretty(&out).unwrap_or_default());
                } else {
                    println!("=== PARABOLA Default Chart Settings ===");
                    print_chart_defaults_summary(&settings);
                }
            },
            "Unexpected response loading default chart settings"
        ),
        DefaultsSubcommand::Presets { json } => ui_dispatch!(
            &Command::GetDefaultChartSettings,
            CommandResult::DefaultChartSettingsResult { presets, .. } => {
                print_json_or(json, &presets, |presets| {
                    println!("=== Chart Default Archetype Presets ({}) ===", presets.len());
                    for p in presets {
                        println!("  [{}] {:24} ({}) — {}", p.badge, p.id, p.name, p.subtitle);
                    }
                });
            },
            "Unexpected response listing presets"
        ),
        DefaultsSubcommand::Preset { preset_id, json } => ui_dispatch!(
            &Command::ApplyChartSettingsPreset { preset_id },
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.default_chart_settings, |d| {
                    println!("Applied chart defaults preset:");
                    print_chart_defaults_summary(d);
                });
            },
            "Unexpected response applying preset"
        ),
        DefaultsSubcommand::Reset { json } => ui_dispatch!(
            &Command::ResetDefaultChartSettings,
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.default_chart_settings, |d| {
                    println!("Reset chart defaults to PARABOLA Standard:");
                    print_chart_defaults_summary(d);
                });
            },
            "Unexpected response resetting defaults"
        ),
        DefaultsSubcommand::Set(opts) => {
            let CommandResult::DefaultChartSettingsResult { mut settings, .. } =
                dispatch_intent_traced(&Command::GetDefaultChartSettings)
            else {
                return cli_err("Failed loading current default chart settings");
            };
            if let Some(v) = opts.hsys { settings.house_system = v; }
            if let Some(v) = opts.zodiac { settings.zodiac_mode = v; }
            if let Some(v) = opts.ayanamsa { settings.sidereal_ayanamsa = Some(v); }
            if let Some(v) = opts.sidereal_preset { settings.sidereal_preset = v; }
            if let Some(v) = opts.offset { settings.custom_zodiac_offset_deg = v; }
            if let Some(v) = opts.center { settings.coordinate_center = v; }
            if let Some(v) = opts.elevation { settings.observer_elevation_m = v; }
            if let Some(v) = opts.position_mode { settings.position_mode = v; }
            if let Some(v) = opts.plane { settings.plane_mode = v; }
            if let Some(v) = opts.nutation { settings.nutation_enabled = v; }
            if let Some(v) = opts.harmonic { settings.harmonic_number = v; }
            if let Some(v) = opts.parallax_moon { settings.parallax_moon_correction = v; }
            if let Some(v) = opts.body_preset { settings.body_preset = v; }
            if let Some(v) = opts.node_type { settings.node_type = v; }
            if let Some(v) = opts.south_node { settings.include_south_node = v; }
            if let Some(v) = opts.lilith { settings.lilith_type = v; }
            if let Some(v) = opts.asteroids { settings.include_major_asteroids = v; }
            if let Some(v) = opts.pholus { settings.include_pholus = v; }
            if let Some(v) = opts.selena { settings.include_white_moon_selena = v; }
            if let Some(v) = opts.uranian { settings.include_uranian_tnps = v; }
            if let Some(v) = opts.aspects { settings.aspect_set = v; }
            if let Some(v) = opts.orb_profile { settings.orb_profile = v; }
            if let Some(v) = opts.orb_scale { settings.orb_scale = v; }
            if let Some(v) = opts.applying_only { settings.applying_only_aspects = v; }
            if let Some(v) = opts.declinations { settings.include_declination_aspects = v; }
            if let Some(v) = opts.declination_orb { settings.declination_orb_deg = v; }
            if let Some(v) = opts.lots { settings.lot_polarity_mode = v; }
            if let Some(v) = opts.sect { settings.sect_day_boundary = v; }
            if let Some(v) = opts.dignity { settings.dignity_tradition = v; }
            if let Some(v) = opts.allow_modern_master { settings.allow_modern_master_of_nativity = v; }
            if let Some(v) = opts.firdaria_night { settings.firdaria_night_rule = v; }
            if let Some(v) = opts.wheel_orientation { settings.wheel_orientation = v; }
            if let Some(v) = opts.wheel_rotation { settings.wheel_rotation_offset_deg = v; }
            if let Some(v) = opts.wheel_direction { settings.wheel_direction = v; }
            if let Some(v) = opts.deg_precision { settings.degree_label_precision = v; }
            if let Some(v) = opts.ring_style { settings.zodiac_ring_style = v; }
            if let Some(v) = opts.spread { settings.planet_glyph_spread_deg = v; }
            if let Some(v) = opts.retrograde_badge { settings.show_retrograde_badge = v; }
            if let Some(v) = opts.oob_badge { settings.show_oob_badge = v; }
            if let Some(v) = opts.time_precision { settings.default_time_precision = v; }
            if let Some(v) = opts.timeline_span { settings.default_timeline_span = v; }
            if let Some(v) = opts.varga { settings.varga_division = v; }

            ui_dispatch!(
                &Command::SetDefaultChartSettings { settings },
                CommandResult::UiPreferences { preferences } => {
                    print_json_or(opts.json, &preferences.default_chart_settings, |d| {
                        println!("Updated default chart settings:");
                        print_chart_defaults_summary(d);
                    });
                },
                "Unexpected response saving default chart settings"
            )
        }
    }
}

pub fn handle_profile_cli(args: ProfileArgs) -> RecoveryResult<()> {
    match args.action {
        ProfileSubcommand::Show { json } => ui_dispatch!(
            &Command::GetInvestigatorProfile,
            CommandResult::InvestigatorProfileResult { profile } => {
                print_json_or(json, &profile, |profile| {
                    println!("=== Investigator Profile ===");
                    println!(
                        "Name: {} | Handle: {} | Tradition: {} | Lang: {} (2nd: {}) | Case ID: {} | Prompt Completed: {} | Welcome Completed: {}",
                        if profile.display_name.is_empty() { "(unset)" } else { &profile.display_name },
                        if profile.handle.is_empty() { "-" } else { &profile.handle },
                        profile.focus_tradition,
                        profile.effective_language(),
                        profile.secondary_language.as_deref().unwrap_or("none"),
                        profile.case_id.as_deref().unwrap_or("(none)"),
                        profile.prompt_completed,
                        profile.welcome_completed
                    );
                });
            },
            "Unexpected response loading Investigator Profile"
        ),
        ProfileSubcommand::Set {
            name,
            handle,
            pronouns,
            tradition,
            bio,
            case_id,
            language,
            secondary_language,
            json,
        } => {
            let CommandResult::InvestigatorProfileResult { mut profile } =
                dispatch_intent_traced(&Command::GetInvestigatorProfile)
            else {
                return cli_err("Failed loading current Investigator Profile");
            };
            if let Some(v) = name { profile.display_name = v; }
            if let Some(v) = handle { profile.handle = v; }
            if let Some(v) = pronouns { profile.pronouns = v; }
            if let Some(v) = tradition { profile.focus_tradition = v; }
            if let Some(v) = bio { profile.bio = v; }
            if let Some(v) = case_id { profile.case_id = Some(v); }
            if let Some(lang) = language {
                let norm = crate::ui_theme::normalize_language_code(&lang);
                profile.primary_language = norm.clone();
                profile.active_language = norm;
            }
            if let Some(sec) = secondary_language {
                profile.secondary_language =
                    crate::ui_theme::normalize_optional_language_code(Some(&sec));
            }
            profile.prompt_completed = true;
            ui_dispatch!(
                &Command::SetInvestigatorProfile { profile },
                CommandResult::UiPreferences { preferences } => {
                    print_json_or(json, &preferences.investigator_profile, |p| {
                        println!(
                            "Updated Investigator Profile: {} ({}, lang={})",
                            p.display_name,
                            p.focus_tradition,
                            p.effective_language()
                        );
                    });
                },
                "Unexpected response updating profile"
            )
        }
        ProfileSubcommand::ToggleLanguage { json } => ui_dispatch!(
            &Command::ToggleSecondaryLanguage,
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.investigator_profile, |p| {
                    println!(
                        "Active language: {} (primary={}, secondary={})",
                        p.effective_language(),
                        p.primary_language,
                        p.secondary_language.as_deref().unwrap_or("none")
                    );
                });
            },
            "Unexpected response toggling Investigator language"
        ),
        ProfileSubcommand::Init(opts) => {
            let CommandResult::DefaultChartSettingsResult { mut settings, .. } =
                dispatch_intent_traced(&Command::GetDefaultChartSettings)
            else {
                return cli_err("Failed loading current chart settings");
            };
            if let Some(h) = opts.hsys { settings.house_system = h; }
            if let Some(z) = opts.zodiac { settings.zodiac_mode = z; }
            if let Some(a) = opts.ayanamsa { settings.sidereal_ayanamsa = Some(a); }

            let chart = opts.date.map(|d_raw| {
                let parts: Vec<&str> = d_raw.trim().split('-').collect();
                let year = parts.first().and_then(|s| s.parse::<i32>().ok()).unwrap_or(1995);
                let month = parts.get(1).and_then(|s| s.parse::<u32>().ok());
                let day = parts.get(2).and_then(|s| s.parse::<u32>().ok());
                let (time_type, time_str) = match opts.time {
                    Some(t) if !t.trim().is_empty() => ("EXACT".to_string(), Some(t)),
                    _ => ("NOON".to_string(), None),
                };
                crate::cases::CaseChartInput {
                    id: None,
                    label: format!("{} — Natal", opts.name),
                    role: "natal".to_string(),
                    pronouns: opts.pronouns.clone(),
                    year,
                    month,
                    day,
                    time_type,
                    time_str,
                    location_name: opts.location.filter(|s| !s.trim().is_empty()),
                    timezone: None,
                    lat: None,
                    lon: None,
                    hsys: settings.house_system.clone(),
                    sidereal_ayanamsa: if settings.zodiac_mode == "sidereal" {
                        settings.sidereal_ayanamsa
                    } else {
                        None
                    },
                    sidereal_config: None,
                    ..Default::default()
                }
            });

            let cmd = Command::CreateInvestigatorCase {
                display_name: opts.name,
                handle: opts.handle.unwrap_or_default(),
                pronouns: opts.pronouns.unwrap_or_default(),
                focus_tradition: opts.tradition,
                bio: opts.bio.unwrap_or_default(),
                primary_language: None,
                secondary_language: None,
                chart,
                chart_settings: Some(settings),
            };
            ui_dispatch!(
                &cmd,
                CommandResult::InvestigatorProfileSaved { case, preferences } => {
                    if opts.json {
                        let out = serde_json::json!({
                            "case": case,
                            "profile": preferences.investigator_profile,
                            "defaultChartSettings": preferences.default_chart_settings,
                        });
                        println!("{}", serde_json::to_string_pretty(&out).unwrap_or_default());
                    } else {
                        println!(
                            "Investigator Profile saved for {} (case: {})",
                            preferences.investigator_profile.display_name,
                            preferences
                                .investigator_profile
                                .case_id
                                .as_deref()
                                .unwrap_or("none")
                        );
                    }
                },
                "Unexpected response initializing Investigator Profile"
            )
        }
        ProfileSubcommand::DismissPrompt { json } => ui_dispatch!(
            &Command::DismissInvestigatorPrompt,
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.investigator_profile, |_| {
                    println!("Marked Investigator prompt as completed.");
                });
            },
            "Unexpected response dismissing Investigator prompt"
        ),
        ProfileSubcommand::Welcome {
            complete,
            reset,
            json,
        } => {
            if complete == reset {
                return cli_err("choose exactly one of --complete or --reset");
            }
            let CommandResult::InvestigatorProfileResult { mut profile } =
                dispatch_intent_traced(&Command::GetInvestigatorProfile)
            else {
                return cli_err("Failed loading current Investigator Profile");
            };
            profile.welcome_completed = complete;
            ui_dispatch!(
                &Command::SetInvestigatorProfile { profile },
                CommandResult::UiPreferences { preferences } => {
                    let state = preferences.investigator_profile.welcome_completed;
                    print_json_or(json, &preferences.investigator_profile, |_| {
                        println!(
                            "Welcome tour completed: {}",
                            if state { "yes" } else { "no (will show on next launch)" }
                        );
                    });
                },
                "Unexpected response updating welcome tour state"
            )
        }
    }
}

#[derive(Args)]
pub struct WorkspaceArgs {
    #[command(subcommand)]
    pub action: WorkspaceSubcommand,
}

#[derive(Subcommand)]
pub enum WorkspaceSubcommand {
    /// Show multi-tab, multi-window, and session restore preferences
    Status {
        #[arg(long)]
        json: bool,
    },
    /// Configure multi-tab browser mode, multi-window support, and tab strip layout
    Set {
        #[arg(long)]
        multi_tab: Option<bool>,
        #[arg(long)]
        multi_window: Option<bool>,
        #[arg(long)]
        restore_tabs: Option<bool>,
        #[arg(long)]
        link_time: Option<bool>,
        #[arg(long)]
        tab_bar: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// List saved browser workspace tabs
    Tabs {
        #[arg(long)]
        json: bool,
    },
    /// Launch an independent PARABOLA desktop window
    NewWindow {
        #[arg(long)]
        route: Option<String>,
        #[arg(long)]
        case: Option<String>,
        #[arg(long)]
        chart: Option<String>,
        #[arg(long)]
        deep_link: Option<String>,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Inspect, detect, or set the user's presumptive "Here & Now" location
    Location {
        #[arg(long)]
        detect: bool,
        #[arg(long, allow_hyphen_values = true)]
        lat: Option<f64>,
        #[arg(long, allow_hyphen_values = true)]
        lon: Option<f64>,
        #[arg(long)]
        name: Option<String>,
        #[arg(long)]
        tz: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

fn print_workspace_summary(ws: &crate::ui_theme::WorkspacePreferences) {
    println!("=== PARABOLA Browser Workspace & Multi-Window ===");
    println!("  Multi-Tab Browser Mode : {}", ws.multi_tab_enabled);
    println!("  Multiple Windows       : {}", ws.multi_window_enabled);
    println!("  Restore Tabs on Launch : {}", ws.reopen_tabs_on_startup);
    println!("  Sync Time Across Split : {}", ws.link_time_across_split);
    println!("  Tab Bar Position       : {}", ws.tab_bar_position);
    println!(
        "  Saved Tabs             : {} (active idx {})",
        ws.saved_tabs.len(),
        ws.active_tab_index
    );
}

pub fn handle_workspace_cli(args: WorkspaceArgs) -> RecoveryResult<()> {
    match args.action {
        WorkspaceSubcommand::Status { json } => ui_dispatch!(
            &Command::GetWorkspacePreferences,
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.workspace, print_workspace_summary);
            },
            "Unexpected response loading workspace preferences"
        ),
        WorkspaceSubcommand::Set {
            multi_tab,
            multi_window,
            restore_tabs,
            link_time,
            tab_bar,
            json,
        } => {
            let CommandResult::UiPreferences { preferences } =
                dispatch_intent_traced(&Command::GetWorkspacePreferences)
            else {
                return cli_err("Failed loading workspace preferences");
            };
            let mut next = preferences.workspace;
            if let Some(v) = multi_tab { next.multi_tab_enabled = v; }
            if let Some(v) = multi_window { next.multi_window_enabled = v; }
            if let Some(v) = restore_tabs { next.reopen_tabs_on_startup = v; }
            if let Some(v) = link_time { next.link_time_across_split = v; }
            if let Some(v) = tab_bar { next.tab_bar_position = v; }
            ui_dispatch!(
                &Command::SetWorkspacePreferences { preferences: next },
                CommandResult::UiPreferences { preferences } => {
                    print_json_or(json, &preferences.workspace, print_workspace_summary);
                },
                "Unexpected response updating workspace preferences"
            )
        }
        WorkspaceSubcommand::Tabs { json } => ui_dispatch!(
            &Command::GetWorkspacePreferences,
            CommandResult::UiPreferences { preferences } => {
                print_json_or(json, &preferences.workspace.saved_tabs, |tabs| {
                    println!("=== Saved Workspace Tabs ({}) ===", tabs.len());
                    for (i, tab) in tabs.iter().enumerate() {
                        let active = if i == preferences.workspace.active_tab_index { "*" } else { " " };
                        let pin = if tab.pinned { "[PIN]" } else { "" };
                        let sync = if tab.linked_time { "[SYNC]" } else { "" };
                        println!(" [{active}] {:12} | {} ({}) {pin}{sync}", tab.id, tab.title, tab.route);
                    }
                });
            },
            "Unexpected response listing saved tabs"
        ),
        WorkspaceSubcommand::NewWindow {
            route,
            case,
            chart,
            deep_link,
            title,
            json,
        } => {
            let cmd = Command::OpenWorkspaceWindow {
                route,
                case_id: case,
                chart_id: chart,
                deep_link,
                title,
                args_json: None,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::GuiLaunched { result } => {
                    print_json_or(json, &result, |r| println!("{} ({})", r.message, r.deep_link_uri));
                },
                "Unexpected response opening workspace window"
            )
        }
        WorkspaceSubcommand::Location {
            detect,
            lat,
            lon,
            name,
            tz,
            json,
        } => {
            let cmd = match (lat, lon) {
                (Some(la), Some(lo)) => Command::SetUserLocation {
                    lat: la,
                    lon: lo,
                    location_name: name,
                    timezone: tz,
                    source: Some("cli".to_string()),
                },
                _ if detect || tz.is_some() => Command::DetectUserLocation {
                    lat: None,
                    lon: None,
                    timezone_hint: tz,
                    source: Some("cli".to_string()),
                    persist: true,
                },
                _ => Command::GetUserLocation,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::UserLocationResult { location, .. } => {
                    print_json_or(json, &location, |loc| {
                        println!("=== PARABOLA User Location (Here & Now) ===");
                        println!("  Location : {}", loc.location_name);
                        println!("  Coords   : {:.4}, {:.4}", loc.lat, loc.lon);
                        println!("  Timezone : {}", loc.timezone);
                        println!("  Source   : {}", loc.source);
                    });
                },
                "Unexpected response resolving user location"
            )
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Arabic Parts CLI (`parabola parts ...`)
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Args, Debug, Clone)]
pub struct CelestialQueryOpts {
    #[arg(long)]
    pub jd: f64,
    #[arg(long, allow_hyphen_values = true)]
    pub lat: f64,
    #[arg(long, allow_hyphen_values = true)]
    pub lon: f64,
    #[arg(long, default_value = "W")]
    pub hsys: String,
    #[arg(long)]
    pub ayanamsa: Option<i32>,
    #[arg(long)]
    pub json: bool,
}

#[derive(Args)]
pub struct PartsArgs {
    #[command(subcommand)]
    pub action: PartsSubcommand,
}

#[derive(Subcommand)]
pub enum PartsSubcommand {
    /// List traditional and modern Arabic Parts in the catalog
    List {
        #[arg(long)]
        query: Option<String>,
        #[arg(long)]
        category: Option<String>,
        #[arg(long)]
        traditional_only: bool,
        #[arg(long)]
        json: bool,
    },
    /// Compute Arabic Parts for a given Julian Date and coordinates
    Compute {
        #[command(flatten)]
        celestial: CelestialQueryOpts,
        #[arg(long)]
        query: Option<String>,
        #[arg(long)]
        category: Option<String>,
        #[arg(long)]
        traditional_only: bool,
        #[arg(long)]
        polarity: Option<String>,
    },
}

pub fn handle_parts_cli(args: PartsArgs) -> RecoveryResult<()> {
    match args.action {
        PartsSubcommand::List {
            query,
            category,
            traditional_only,
            json,
        } => {
            let cmd = Command::ListArabicPartsCatalog {
                query,
                category,
                traditional_only,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::ArabicPartsCatalogResult { parts } => {
                    print_json_or(json, &parts, |parts| {
                        println!("=== PARABOLA Arabic Parts Catalog ({} entries) ===", parts.len());
                        for p in parts {
                            let night = p
                                .formula_night_text
                                .as_ref()
                                .map(|n| format!(" | Night: {n}"))
                                .unwrap_or_default();
                            println!(
                                " - {:28} [{:15}] Day: {}{}",
                                p.name, p.category, p.formula_day_text, night
                            );
                        }
                    });
                },
                "Unexpected response listing Arabic Parts catalog"
            )
        }
        PartsSubcommand::Compute {
            celestial,
            query,
            category,
            traditional_only,
            polarity,
        } => {
            let cmd = Command::GetArabicParts {
                jd_ut: celestial.jd,
                lat: celestial.lat,
                lon: celestial.lon,
                hsys: celestial.hsys,
                sidereal_ayanamsa: celestial.ayanamsa,
                query,
                category,
                traditional_only,
                lot_polarity_mode: polarity,
                include_ids: Vec::new(),
                body_ids: Vec::new(),
                sidereal_config: None,
                options: None,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::ArabicPartsResult { result } => {
                    print_json_or(celestial.json, &result, |result| {
                        println!(
                            "=== PARABOLA Arabic Parts ({} / {}, {}, DayChart={}) ===",
                            result.parts.len(),
                            result.total_catalog_count,
                            result.zodiac_mode,
                            result.is_day_chart
                        );
                        for p in &result.parts {
                            println!(
                                " - {:28} {:02}°{:02}'{:02}\" {:11} H{:02}  ({})",
                                p.name, p.deg, p.min, p.sec, p.sign_name, p.house, p.formula_summary
                            );
                        }
                    });
                },
                "Unexpected response computing Arabic Parts"
            )
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Fixed Stars CLI (`parabola stars ...`)
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Args)]
pub struct StarsArgs {
    #[command(subcommand)]
    pub action: StarsSubcommand,
}

#[derive(Subcommand)]
pub enum StarsSubcommand {
    /// List curated astrological and Behenian fixed stars
    List {
        #[arg(long)]
        catalog: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Compute precessed Fixed Stars & planet/angle conjunctions for a chart
    Compute {
        #[command(flatten)]
        celestial: CelestialQueryOpts,
        #[arg(long)]
        catalog: Option<String>,
        #[arg(long)]
        orb: Option<f64>,
        #[arg(long)]
        conjunctions_only: bool,
    },
}

pub fn handle_stars_cli(args: StarsArgs) -> RecoveryResult<()> {
    match args.action {
        StarsSubcommand::List { catalog, json } => {
            let cmd = Command::ListFixedStarsCatalog { catalog };
            ui_dispatch!(
                &cmd,
                CommandResult::FixedStarsCatalogResult { stars } => {
                    print_json_or(json, &stars, |stars| {
                        println!("=== PARABOLA Fixed Stars Catalog ({} entries) ===", stars.len());
                        for s in stars {
                            println!(
                                " * {:18} ({:6}, {:13}) mag {:5.2} | {} — {}",
                                s.name, s.bayer, s.constellation, s.mag, s.nature, s.brief
                            );
                        }
                    });
                },
                "Unexpected response listing Fixed Stars catalog"
            )
        }
        StarsSubcommand::Compute {
            celestial,
            catalog,
            orb,
            conjunctions_only,
        } => {
            let cmd = Command::GetFixedStars {
                jd_ut: celestial.jd,
                lat: celestial.lat,
                lon: celestial.lon,
                hsys: celestial.hsys,
                sidereal_ayanamsa: celestial.ayanamsa,
                catalog,
                orb_deg: orb,
                conjunctions_only: Some(conjunctions_only),
                max_magnitude: None,
                pinned_ids: Vec::new(),
                body_ids: Vec::new(),
                sidereal_config: None,
                options: None,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::FixedStarsResult { result } => {
                    print_json_or(celestial.json, &result, |result| {
                        println!(
                            "=== PARABOLA Fixed Stars ({} / {}, {}, orb={:.2}°) ===",
                            result.stars.len(),
                            result.total_catalog_count,
                            result.zodiac_mode,
                            result.orb_deg
                        );
                        for s in &result.stars {
                            let conj_txt = if s.contacts.is_empty() {
                                String::new()
                            } else {
                                let parts: Vec<String> = s
                                    .contacts
                                    .iter()
                                    .map(|c| format!("{} {:.2}°", c.target_name, c.orb_deg))
                                    .collect();
                                format!(" [Conjunct: {}]", parts.join(", "))
                            };
                            println!(
                                " * {:18} {:02}°{:02}'{:02}\" {:11} H{:02} mag {:4.2}{}",
                                s.name, s.deg, s.min, s.sec, s.sign_name, s.house, s.mag, conj_txt
                            );
                        }
                    });
                },
                "Unexpected response computing Fixed Stars"
            )
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// NASA/JPL NAIF 300-Asteroid CLI (`parabola asteroids ...`) & License Notice
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Args)]
pub struct AsteroidArgs {
    #[command(subcommand)]
    pub action: AsteroidSubcommand,
}

#[derive(Subcommand)]
pub enum AsteroidSubcommand {
    /// List curated or all 300 NASA/JPL NAIF asteroids
    List {
        #[arg(long)]
        tier: Option<String>,
        #[arg(long)]
        query: Option<String>,
        #[arg(long)]
        orbit_class: Option<String>,
        #[arg(long)]
        limit: Option<usize>,
        #[arg(long)]
        json: bool,
    },
    /// Compute asteroid positions and natal/chart contacts
    Chart {
        #[command(flatten)]
        celestial: CelestialQueryOpts,
        #[arg(long)]
        tier: Option<String>,
        /// Comma-separated asteroid specs (e.g. "Eros,#16,10001")
        #[arg(long)]
        ids: Option<String>,
        #[arg(long)]
        orb: Option<f64>,
        #[arg(long)]
        conjunctions_only: bool,
        #[arg(long)]
        no_contacts: bool,
    },
    /// Scan all 300 NASA asteroids for tightest chart contacts
    Scan {
        #[command(flatten)]
        celestial: CelestialQueryOpts,
        #[arg(long)]
        max_orb: Option<f64>,
        #[arg(long, default_value = "conjunction")]
        mode: String,
        #[arg(long, default_value_t = 25)]
        top: usize,
    },
    /// Pin an asteroid to the overlay (`Eros`, `#433`, or `10433`)
    Pin {
        spec: String,
        #[arg(long)]
        json: bool,
    },
    /// Unpin an asteroid from the overlay
    Unpin {
        spec: String,
        #[arg(long)]
        json: bool,
    },
    /// Promote (or demote) an asteroid directly into the primary aspect wheel
    Promote {
        spec: String,
        #[arg(long)]
        remove: bool,
        #[arg(long)]
        json: bool,
    },
}

fn parse_asteroid_spec_list(raw: Option<&str>) -> Result<Vec<i32>, String> {
    let Some(text) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(Vec::new());
    };
    let mut out = Vec::new();
    for tok in text.split([',', ';']) {
        let t = tok.trim();
        if !t.is_empty() {
            out.push(crate::asteroids::parse_asteroid_spec(t)?);
        }
    }
    Ok(out)
}

pub fn handle_asteroids_cli(args: AsteroidArgs) -> RecoveryResult<()> {
    match args.action {
        AsteroidSubcommand::List {
            tier,
            query,
            orbit_class,
            limit,
            json,
        } => {
            let cmd = Command::GetAsteroidCatalog {
                tier,
                query,
                orbit_class,
                limit,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::AsteroidCatalogResult { asteroids, total_count } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&serde_json::json!({
                            "asteroids": asteroids,
                            "totalCount": total_count,
                        })).unwrap_or_default());
                    } else {
                        println!("=== NASA/JPL NAIF 300-Asteroid Catalog ({} shown / {} total) ===", asteroids.len(), total_count);
                        for a in &asteroids {
                            println!(
                                " #{:<4} {:<16} {:<3} [{:<16}] a={:.3}AU e={:.3} vmax={:.2}°/d swe={}",
                                a.mpc_number, a.name, a.glyph, a.orbit_class, a.semi_major_au, a.eccentricity, a.max_geo_speed_deg_day, a.body_id
                            );
                        }
                    }
                },
                "Unexpected response listing asteroids"
            )
        }
        AsteroidSubcommand::Chart {
            celestial,
            tier,
            ids,
            orb,
            conjunctions_only,
            no_contacts,
        } => {
            let asteroid_ids = match parse_asteroid_spec_list(ids.as_deref()) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let cmd = Command::ComputeAsteroidPositions {
                jd_ut: celestial.jd,
                lat: celestial.lat,
                lon: celestial.lon,
                hsys: celestial.hsys,
                sidereal_ayanamsa: celestial.ayanamsa,
                tier,
                asteroid_ids,
                orb_deg: orb,
                conjunctions_only: if conjunctions_only { Some(true) } else { None },
                pinned_ids: Vec::new(),
                body_ids: Vec::new(),
                include_contacts: !no_contacts,
                sidereal_config: None,
                options: None,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::AsteroidPositionsResult { result } => {
                    print_json_or(celestial.json, &result, |res| {
                        println!(
                            "=== PARABOLA 300-Asteroid Positions ({} evaluated / {}, {}, orb={:.2}°) ===",
                            res.asteroids.len(),
                            res.total_catalog_count,
                            res.zodiac_mode,
                            res.orb_deg
                        );
                        if let Some(note) = &res.coverage_note {
                            println!("  Note: {note}");
                        }
                        for a in &res.asteroids {
                            let rx = if a.is_retrograde { "R" } else { " " };
                            let ctxt = if a.contacts.is_empty() {
                                String::new()
                            } else {
                                let parts: Vec<String> = a
                                    .contacts
                                    .iter()
                                    .map(|c| format!("{} {} {:.2}°", c.aspect_name, c.target_name, c.orb_deg))
                                    .collect();
                                format!(" [{}]", parts.join(", "))
                            };
                            println!(
                                " #{:<4} {:<14} {} H{:02} {}{}",
                                a.mpc_number, a.name, a.formatted_lon, a.house, rx, ctxt
                            );
                        }
                    });
                },
                "Unexpected response computing asteroids"
            )
        }
        AsteroidSubcommand::Scan {
            celestial,
            max_orb,
            mode,
            top,
        } => {
            let cmd = Command::ScanChartAsteroids {
                jd_ut: celestial.jd,
                lat: celestial.lat,
                lon: celestial.lon,
                hsys: celestial.hsys,
                sidereal_ayanamsa: celestial.ayanamsa,
                max_orb_deg: max_orb,
                aspect_mode: Some(mode),
                top_n: Some(top),
                sidereal_config: None,
                options: None,
            };
            ui_dispatch!(
                &cmd,
                CommandResult::AsteroidScanResult { result } => {
                    print_json_or(celestial.json, &result, |res| {
                        println!(
                            "=== PARABOLA 300-Asteroid Scan ({} scanned, mode={}, maxOrb={:.2}°, {} hits) ===",
                            res.total_scanned, res.aspect_mode, res.max_orb_deg, res.hits.len()
                        );
                        if let Some(note) = &res.coverage_note {
                            println!("  Note: {note}");
                        }
                        for h in &res.hits {
                            let app = if h.contact.is_applying { "app" } else { "sep" };
                            println!(
                                " #{:<4} {:<14} ({}) {:10} {:10} orb {:.3}° [{}]",
                                h.mpc_number, h.name, h.formatted_lon, h.contact.aspect_name, h.contact.target_name, h.contact.orb_deg, app
                            );
                        }
                    });
                },
                "Unexpected response scanning asteroids"
            )
        }
        AsteroidSubcommand::Pin { spec, json } => {
            let sid = match crate::asteroids::parse_asteroid_spec(&spec) {
                Ok(id) => id,
                Err(e) => return cli_err(e),
            };
            let cmd = Command::SetAsteroidPreferences {
                show_overlay: None,
                tier: None,
                orb_deg: None,
                conjunctions_only: None,
                pinned_ids: None,
                promoted_body_ids: None,
                add_pinned_ids: vec![sid],
                remove_pinned_ids: Vec::new(),
                add_promoted_ids: Vec::new(),
                remove_promoted_ids: Vec::new(),
            };
            ui_dispatch!(
                &cmd,
                CommandResult::UiPreferences { preferences } => {
                    print_json_or(json, &preferences.default_chart_settings, |d| {
                        println!("Pinned asteroid (SWE {sid}). Pinned list: {:?}", d.pinned_asteroid_ids);
                    });
                },
                "Unexpected response pinning asteroid"
            )
        }
        AsteroidSubcommand::Unpin { spec, json } => {
            let sid = match crate::asteroids::parse_asteroid_spec(&spec) {
                Ok(id) => id,
                Err(e) => return cli_err(e),
            };
            let cmd = Command::SetAsteroidPreferences {
                show_overlay: None,
                tier: None,
                orb_deg: None,
                conjunctions_only: None,
                pinned_ids: None,
                promoted_body_ids: None,
                add_pinned_ids: Vec::new(),
                remove_pinned_ids: vec![sid],
                add_promoted_ids: Vec::new(),
                remove_promoted_ids: Vec::new(),
            };
            ui_dispatch!(
                &cmd,
                CommandResult::UiPreferences { preferences } => {
                    print_json_or(json, &preferences.default_chart_settings, |d| {
                        println!("Unpinned asteroid (SWE {sid}). Pinned list: {:?}", d.pinned_asteroid_ids);
                    });
                },
                "Unexpected response unpinning asteroid"
            )
        }
        AsteroidSubcommand::Promote { spec, remove, json } => {
            let sid = match crate::asteroids::parse_asteroid_spec(&spec) {
                Ok(id) => id,
                Err(e) => return cli_err(e),
            };
            let cmd = Command::SetAsteroidPreferences {
                show_overlay: None,
                tier: None,
                orb_deg: None,
                conjunctions_only: None,
                pinned_ids: None,
                promoted_body_ids: None,
                add_pinned_ids: Vec::new(),
                remove_pinned_ids: Vec::new(),
                add_promoted_ids: if remove { Vec::new() } else { vec![sid] },
                remove_promoted_ids: if remove { vec![sid] } else { Vec::new() },
            };
            ui_dispatch!(
                &cmd,
                CommandResult::UiPreferences { preferences } => {
                    print_json_or(json, &preferences.default_chart_settings, |d| {
                        println!("Promoted asteroids ({}/16): {:?}", d.promoted_asteroid_body_ids.len(), d.promoted_asteroid_body_ids);
                    });
                },
                "Unexpected response updating promoted asteroids"
            )
        }
    }
}

pub fn print_license_summary() {
    if let CommandResult::LicenseInfoResult { license } =
        dispatch_intent_traced(&Command::GetLicenseInfo)
    {
        println!("PARABOLA {} — {} ({})", license.version, license.title, license.spdx);
        println!("{}", license.copyright);
        println!("\n{}", license.warranty_notice);
        println!("\n{}", license.source_offer_notice);
        println!("\nEphemeris Provenance:");
        for note in &license.ephemeris_notices {
            println!("  * {note}");
        }
        println!("\nBundled Components:");
        for comp in &license.components {
            println!("  - {} [{}]: {}", comp.name, comp.license, comp.notice);
        }
    }
}

pub fn handle_license_cli(json: bool) -> RecoveryResult<()> {
    ui_dispatch!(
        &Command::GetLicenseInfo,
        CommandResult::LicenseInfoResult { license } => {
            if json {
                println!("{}", serde_json::to_string_pretty(&license).unwrap_or_default());
            } else {
                println!("PARABOLA {} — {} ({})", license.version, license.title, license.spdx);
                println!("{}", license.copyright);
                println!("\n{}", license.warranty_notice);
                println!("\n{}", license.source_offer_notice);
                println!("\nEphemeris Provenance:");
                for note in &license.ephemeris_notices {
                    println!("  * {note}");
                }
                println!("\nBundled Components:");
                for comp in &license.components {
                    println!("  - {} [{}]: {}", comp.name, comp.license, comp.notice);
                }
            }
        },
        "Unexpected response loading license info"
    )
}
