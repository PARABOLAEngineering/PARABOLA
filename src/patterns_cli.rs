//! CLI subcommands for PARABOLA's All-Time Celestial Pattern Search,
//! Moon-Phase Separation, Return Push Alerts & Knowledgebase (`parabola patterns ...`).

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err as err_fatal};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::patterns::{
    AspectClauseSpec, CelestialPatternQuery, MoonPhaseOctant, PatternMatchMode,
    PatternScanDirection, PatternTarget, build_preset_pattern_query, current_utc_jd,
    gregorian_year_to_jd, parse_aspect_angle_loose, parse_body_id_loose,
};

#[derive(Args)]
pub struct PatternArgs {
    #[command(subcommand)]
    pub action: PatternSubcommand,
}

#[derive(Subcommand)]
pub enum PatternSubcommand {
    /// Search for arbitrary combinations of planetary/natal aspects across all of time (DE441)
    Search {
        /// Clause in "BodyA:Aspect:BodyB[:Orb]" or "BodyA:Aspect:Deg(lon)[:Orb]" format (repeatable)
        #[arg(long = "clause")]
        clauses: Vec<String>,
        /// Optional preset key (e.g. saturn_return, great_conjunction, outer_triple_conjunction)
        #[arg(long)]
        preset: Option<String>,
        /// Optional Case ID for chart-relative presets (e.g. saturn_return)
        #[arg(long)]
        case: Option<String>,
        /// Require all clauses (all) or any clause (any)
        #[arg(long, default_value = "all")]
        mode: String,
        /// Separate matches across all 8 Moon phase octants
        #[arg(long)]
        separate_by_moon_phase: bool,
        /// Optional Moon phase filter (repeatable: new_moon..waning_crescent)
        #[arg(long = "moon-phase")]
        moon_phases: Vec<String>,
        /// Require solar/lunar eclipse alignment inside active windows
        #[arg(long)]
        eclipse_only: bool,
        /// Optional start Gregorian year (negative = Astronomical year, e.g. -500 = 501 BCE)
        #[arg(long)]
        start_year: Option<i32>,
        /// Optional end Gregorian year
        #[arg(long)]
        end_year: Option<i32>,
        /// Scan direction: nearest | forward | backward
        #[arg(long, default_value = "nearest")]
        direction: String,
        /// Maximum windows to return
        #[arg(long, default_value_t = 64)]
        max_results: usize,
        /// Optional legacy ephemeris sidereal ayanamsha code
        #[arg(long)]
        sidereal: Option<i32>,
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
    /// Extract a chart/epoch's aspect pattern and find historical & future matches
    Similar {
        /// Epoch JD UT (defaults to current UTC time)
        #[arg(long)]
        jd: Option<f64>,
        /// Match mode: mundane_sky | natal_transits
        #[arg(long, default_value = "mundane_sky")]
        mode: String,
        /// Maximum clauses to extract from source epoch
        #[arg(long, default_value_t = 2)]
        max_clauses: usize,
        /// Orb tolerance in degrees
        #[arg(long, default_value_t = 3.0)]
        orb: f64,
        /// Maximum similar epochs to return
        #[arg(long, default_value_t = 24)]
        max_results: usize,
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
    /// Evaluate approaching Saturn Returns, lifecycle returns & saved watches
    Alerts {
        /// Lookahead window in days
        #[arg(long, default_value_t = 365.0)]
        lookahead_days: f64,
        /// Optional Case ID filter
        #[arg(long)]
        case: Option<String>,
        /// Dispatch a native OS notification (Linux, macOS, Windows) for the top alert
        #[arg(long)]
        notify: bool,
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
    /// Manage Transit Watches: alerts for any upcoming aspect, chart optional.
    Watch {
        #[command(subcommand)]
        action: WatchSubcommand,
    },
    /// Browse or read compiled Knowledgebase articles (kb://...)
    Kb {
        /// Article slug or deep link URI (omit to list catalog)
        slug: Option<String>,
        /// Filter by category: transits | aspects | lunations | cycles
        #[arg(long)]
        category: Option<String>,
        /// Keyword search filter
        #[arg(long)]
        search: Option<String>,
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
}

#[derive(Subcommand)]
pub enum WatchSubcommand {
    /// List saved transit watches
    List {
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
    /// Add a transit watch: any body/aspect/target, with or without a chart
    Add {
        /// Clause in "BodyA:Aspect:BodyB[:Orb]" or "BodyA:Aspect:Deg(lon)[:Orb]" format
        #[arg(long = "clause", required = true)]
        clauses: Vec<String>,
        /// Watch label (defaults to the clause description)
        #[arg(long)]
        title: Option<String>,
        /// Lookahead window in days
        #[arg(long, default_value_t = 365.0)]
        lookahead_days: f64,
        /// Optional Case ID to link the watch to a saved chart
        #[arg(long)]
        case: Option<String>,
        /// Optional Chart ID to link the watch to a saved chart
        #[arg(long)]
        chart: Option<String>,
        /// Save the watch disabled
        #[arg(long)]
        disabled: bool,
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
    /// Remove a transit watch by ID
    Remove {
        /// Watch ID (from `patterns watch list`)
        id: String,
        /// Output raw JSON
        #[arg(long)]
        json: bool,
    },
}

fn print_watches(watches: &[crate::patterns::PatternWatchRule], json: bool) {
    if json {
        println!(
            "{}",
            serde_json::to_string_pretty(watches).unwrap_or_default()
        );
        return;
    }
    println!("=== PARABOLA Transit Watches ({} saved) ===", watches.len());
    for w in watches {
        let link = match (&w.case_id, &w.chart_id) {
            (Some(c), Some(ch)) => format!("case {c} / chart {ch}"),
            (Some(c), None) => format!("case {c}"),
            _ => "sky only".to_string(),
        };
        println!(
            "  [{}] {} | {} | lookahead {:.0}d",
            if w.enabled { "on" } else { "off" },
            w.title,
            link,
            w.lookahead_days
        );
        println!("      id: {}", w.id);
    }
}

fn parse_cli_clause(spec: &str) -> Result<AspectClauseSpec, String> {
    let parts: Vec<&str> = spec.split(':').map(str::trim).collect();
    if parts.len() < 3 {
        return Err(format!(
            "Invalid clause '{spec}'. Expected 'BodyA:Aspect:BodyB[:Orb]' or 'BodyA:Aspect:Deg(lon)[:Orb]'"
        ));
    }
    let body_a = parse_body_id_loose(parts[0])?;
    let (angle_deg, _) = parse_aspect_angle_loose(parts[1])?;
    let target = if let Some(inner) = parts[2]
        .strip_prefix("Deg(")
        .or_else(|| parts[2].strip_prefix("deg("))
        .and_then(|s| s.strip_suffix(')'))
    {
        let deg: f64 = inner
            .trim()
            .parse()
            .map_err(|_| format!("Invalid Deg(...) longitude '{}'", parts[2]))?;
        PatternTarget::FixedLongitude {
            lon_deg: deg.rem_euclid(360.0),
            label: format!("Fixed {:.2}°", deg.rem_euclid(360.0)),
            natal_body_id: None,
        }
    } else {
        let body_b = parse_body_id_loose(parts[2])?;
        PatternTarget::SkyBody { body_b }
    };
    let orb_deg = if let Some(raw_orb) = parts.get(3) {
        raw_orb
            .parse::<f64>()
            .map_err(|_| format!("Invalid orb '{raw_orb}'"))?
    } else {
        3.0
    };

    Ok(AspectClauseSpec {
        body_a,
        target,
        angle_deg,
        orb_deg,
        applying_only: false,
        channel: Default::default(),
        body_a_sign: None,
        body_b_sign: None,
        body_a_retrograde: None,
    })
}

pub fn handle_patterns_cli(args: PatternArgs) -> RecoveryResult<()> {
    match args.action {
        PatternSubcommand::Search {
            clauses,
            preset,
            case,
            mode,
            separate_by_moon_phase,
            moon_phases,
            eclipse_only,
            start_year,
            end_year,
            direction,
            max_results,
            sidereal,
            json,
        } => {
            let mut query = if let Some(ref pkey) = preset {
                match build_preset_pattern_query(
                    pkey,
                    case.as_deref(),
                    None,
                    None,
                    sidereal,
                    None,
                ) {
                    Ok(q) => q,
                    Err(e) => return err_fatal(e),
                }
            } else {
                CelestialPatternQuery::default()
            };

            for raw in clauses {
                match parse_cli_clause(&raw) {
                    Ok(c) => query.clauses.push(c),
                    Err(e) => return err_fatal(e),
                }
            }
            query.match_mode = if mode.eq_ignore_ascii_case("any") {
                PatternMatchMode::Any
            } else {
                PatternMatchMode::All
            };
            query.separate_by_moon_phase = separate_by_moon_phase;
            for raw_ph in moon_phases {
                match MoonPhaseOctant::parse_loose(&raw_ph) {
                    Ok(ph) => query.moon_phases.push(ph),
                    Err(e) => return err_fatal(e),
                }
            }
            query.eclipse_only = eclipse_only;
            if let Some(sy) = start_year {
                query.jd_start = Some(gregorian_year_to_jd(sy, 1, 1));
            }
            if let Some(ey) = end_year {
                query.jd_end = Some(gregorian_year_to_jd(ey, 12, 31));
            }
            query.scan_direction = match direction.trim().to_ascii_lowercase().as_str() {
                "forward" | "asc" => PatternScanDirection::Forward,
                "backward" | "reverse" | "desc" => PatternScanDirection::Backward,
                _ => PatternScanDirection::NearestToCurrent,
            };
            query.max_results = max_results;
            if sidereal.is_some() {
                query.sidereal_ayanamsa = sidereal;
            }

            match dispatch_intent_traced(&Command::FindCelestialPatterns { query }) {
                CommandResult::CelestialPatternSearch { result } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&result).unwrap_or_default());
                    } else {
                        println!(
                            "=== PARABOLA All-Time Celestial Pattern Search ({} matches in {:.1} ms, evals={}) ===",
                            result.total_matches, result.elapsed_ms, result.coarse_evaluations
                        );
                        println!(
                            "  Span: {} .. {} (all_time={})",
                            result.scanned_start_utc,
                            result.scanned_end_utc,
                            result.full_de441_all_time
                        );
                        if result.query.separate_by_moon_phase {
                            println!("  Separated by Moon Phases:");
                            for grp in &result.moon_phase_groups {
                                println!(
                                    "    {} {} ({}) -> {} match(es) [{}]",
                                    grp.symbol, grp.label, grp.octant_index, grp.match_count, grp.knowledge_link.slug
                                );
                            }
                        }
                        for m in &result.matches {
                            println!(
                                "  [#{:02}] Peak: {} (max orb {:.3}°, {:.1}d) | {} {} ({:.0}%)",
                                m.match_index + 1,
                                m.peak_date_utc,
                                m.peak_max_orb_deg,
                                m.duration_days,
                                m.moon_phase_symbol,
                                m.moon_phase_label,
                                m.moon_illumination_pct
                            );
                            if !m.exact_passes.is_empty() {
                                let passes: Vec<String> = m
                                    .exact_passes
                                    .iter()
                                    .map(|p| format!("Pass {}: {}{}", p.pass_number, p.date_utc, if p.body_a_retrograde { " [Rx]" } else { "" }))
                                    .collect();
                                println!("        Exact: {}", passes.join(" | "));
                            }
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => err_fatal(reason),
                other => err_fatal(format!("Unexpected pattern search result: {other:?}")),
            }
        }

        PatternSubcommand::Similar {
            jd,
            mode,
            max_clauses,
            orb,
            max_results,
            json,
        } => {
            let source_jd = jd.unwrap_or_else(current_utc_jd);
            let mut extracted = match dispatch_intent_traced(&Command::ExtractChartPattern {
                jd_ut: source_jd,
                mode,
                max_clauses,
                orb_deg: orb,
                include_moon: false,
                sidereal_ayanamsa: None,
                sidereal_config: None,
            }) {
                CommandResult::ExtractedPattern { query } => query,
                CommandResult::Error { reason } => return err_fatal(reason),
                other => return err_fatal(format!("Unexpected ExtractChartPattern result: {other:?}")),
            };
            extracted.max_results = max_results;

            match dispatch_intent_traced(&Command::FindCelestialPatterns { query: extracted }) {
                CommandResult::CelestialPatternSearch { result } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&result).unwrap_or_default());
                    } else {
                        println!(
                            "=== Similar Epochs Across Time ({} matches in {:.1} ms) ===",
                            result.total_matches, result.elapsed_ms
                        );
                        for m in &result.matches {
                            let desc: Vec<String> = m
                                .clause_snapshots
                                .iter()
                                .map(|c| {
                                    format!(
                                        "{} {} {} ({:.2}°)",
                                        c.body_a_name, c.aspect_name, c.target_label, c.orb_error_deg
                                    )
                                })
                                .collect();
                            println!(
                                "  [#{:02}] {} {} | {} | {}",
                                m.match_index + 1,
                                m.moon_phase_symbol,
                                m.peak_date_utc,
                                desc.join(", "),
                                m.knowledge_links
                                    .first()
                                    .map(|k| k.slug.as_str())
                                    .unwrap_or("")
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => err_fatal(reason),
                other => err_fatal(format!("Unexpected pattern result: {other:?}")),
            }
        }

        PatternSubcommand::Alerts {
            lookahead_days,
            case,
            notify,
            json,
        } => match dispatch_intent_traced(&Command::EvaluatePatternAlerts {
            lookahead_days,
            case_id: case,
            include_natal_returns: true,
            reference_jd_ut: None,
        }) {
            CommandResult::PatternAlerts { evaluation } => {
                if notify {
                    if let Some(first) = evaluation.alerts.first() {
                        let _ = crate::os_notify::post(
                            "PARABOLA Pattern Alert",
                            &format!("{}: {}", first.title, first.body),
                            Some(first.deep_link_uri.as_str()),
                        );
                    }
                }
                if json {
                    println!("{}", serde_json::to_string_pretty(&evaluation).unwrap_or_default());
                } else {
                    println!(
                        "=== PARABOLA Lifecycle & Pattern Alerts ({} alerts | {} cases scanned | lookahead {:.0}d) ===",
                        evaluation.alerts.len(),
                        evaluation.cases_scanned,
                        evaluation.lookahead_days
                    );
                    for a in &evaluation.alerts {
                        println!(
                            "  [{}] {} | {} (start in {:.0}d, peak {})",
                            a.stage.to_uppercase(),
                            a.title,
                            a.body,
                            a.days_until_start,
                            a.peak_date_utc
                        );
                        println!("      KB: {}", a.deep_link_uri);
                    }
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => err_fatal(reason),
            other => err_fatal(format!("Unexpected alerts result: {other:?}")),
        },

        PatternSubcommand::Watch { action } => match action {
            WatchSubcommand::List { json } => {
                match dispatch_intent_traced(&Command::ListPatternWatches) {
                    CommandResult::PatternWatches { watches } => {
                        print_watches(&watches, json);
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => err_fatal(reason),
                    other => err_fatal(format!("Unexpected watch list result: {other:?}")),
                }
            }
            WatchSubcommand::Add {
                clauses,
                title,
                lookahead_days,
                case,
                chart,
                disabled,
                json,
            } => {
                let mut query = CelestialPatternQuery::default();
                for raw in &clauses {
                    match parse_cli_clause(raw) {
                        Ok(c) => query.clauses.push(c),
                        Err(e) => return err_fatal(e),
                    }
                }
                let title = title.unwrap_or_else(|| clauses.join(" • "));
                let watch = crate::patterns::PatternWatchRule {
                    id: String::new(),
                    title,
                    enabled: !disabled,
                    case_id: case,
                    chart_id: chart,
                    lookahead_days,
                    query,
                    knowledge_slugs: Vec::new(),
                    created_utc: String::new(),
                };
                match dispatch_intent_traced(&Command::SavePatternWatch { watch }) {
                    CommandResult::PatternWatches { watches } => {
                        print_watches(&watches, json);
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => err_fatal(reason),
                    other => err_fatal(format!("Unexpected watch save result: {other:?}")),
                }
            }
            WatchSubcommand::Remove { id, json } => {
                match dispatch_intent_traced(&Command::DeletePatternWatch { id }) {
                    CommandResult::PatternWatches { watches } => {
                        print_watches(&watches, json);
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => err_fatal(reason),
                    other => err_fatal(format!("Unexpected watch delete result: {other:?}")),
                }
            }
        },

        PatternSubcommand::Kb {
            slug,
            category,
            search,
            json,
        } => {
            if let Some(s) = slug {
                match dispatch_intent_traced(&Command::GetKnowledgeArticle { slug: s, lang: None }) {
                    CommandResult::KnowledgeArticleResult { article } => {
                        if json {
                            println!("{}", serde_json::to_string_pretty(&article).unwrap_or_default());
                        } else {
                            println!("{} {} ({})", article.symbol, article.title, article.slug);
                            println!("  Deep Link : {}", article.deep_link_uri);
                            println!("  Subtitle  : {}", article.subtitle);
                            println!("  Astronomy : {}", article.astronomy);
                            println!("  Astrology : {}", article.astrology);
                            println!("  Guidance  : {}", article.preparation_notes);
                        }
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => err_fatal(reason),
                    other => err_fatal(format!("Unexpected KB result: {other:?}")),
                }
            } else {
                match dispatch_intent_traced(&Command::ListKnowledgeArticles {
                    category,
                    search,
                    lenses: None,
                    tag: None,
                    lang: None,
                }) {
                    CommandResult::KnowledgeArticles { articles } => {
                        if json {
                            println!("{}", serde_json::to_string_pretty(&articles).unwrap_or_default());
                        } else {
                            println!("=== PARABOLA Knowledgebase ({} articles) ===", articles.len());
                            for a in articles {
                                println!("  [{}] {} {} -> {}", a.category, a.symbol, a.title, a.slug);
                            }
                        }
                        RecoveryResult::Success(())
                    }
                    CommandResult::Error { reason } => err_fatal(reason),
                    other => err_fatal(format!("Unexpected KB list result: {other:?}")),
                }
            }
        }
    }
}
