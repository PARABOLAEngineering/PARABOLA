//! CLI subcommands for PARABOLA's Vedic Dasha & Square Chart engine (`parabola dasha ...`).
//! Routes every computation cleanly through the Aphelion Intent Bus.

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};

#[derive(Args, Debug, Clone)]
pub struct DashaArgs {
    #[command(subcommand)]
    pub action: DashaSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum DashaSubcommand {
    /// Compute Vimshottari (120y) or Yogini (36y) Dasha hierarchy for an epoch
    Compute {
        /// Birth Julian Date (UT)
        #[arg(long)]
        jd: f64,
        /// Optional geographic latitude (required only for Lagna-seeded Dashas)
        #[arg(long)]
        lat: Option<f64>,
        /// Optional geographic longitude (required only for Lagna-seeded Dashas)
        #[arg(long)]
        lon: Option<f64>,
        /// House system code (defaults to Whole Sign 'W')
        #[arg(long, default_value = "W")]
        hsys: String,
        /// Dasha system: vimshottari | yogini
        #[arg(long, default_value = "vimshottari")]
        system: String,
        /// Year length basis: tropical_365_2422 | julian_365_25 | sidereal_365_2564 | savana_360
        #[arg(long, default_value = "tropical_365_2422")]
        year_basis: String,
        /// Seed point: moon | lagna
        #[arg(long, default_value = "moon")]
        seed: String,
        /// legacy ephemeris ayanamsa ID (defaults to 1 = Lahiri)
        #[arg(long, default_value_t = 1)]
        ayanamsa: i32,
        /// Reference Julian Date (UT) for marking active period (defaults to UTC now)
        #[arg(long)]
        at_jd: Option<f64>,
        /// Sub-period depth to expand (1=Mahadasha .. 5=Prana)
        #[arg(long, default_value_t = 2)]
        levels: u8,
        /// Total timeline span in years
        #[arg(long)]
        span: Option<f64>,
        /// Emit full JSON payload
        #[arg(long)]
        json: bool,
    },
    /// Render a North Indian Diamond or South Indian 4x4 square chart + baked Dashas
    Chart {
        /// Julian Date (UT)
        #[arg(long)]
        jd: f64,
        /// Latitude
        #[arg(long)]
        lat: f64,
        /// Longitude
        #[arg(long)]
        lon: f64,
        /// Square layout style: north | south
        #[arg(long, default_value = "north")]
        style: String,
        /// legacy ephemeris ayanamsa ID (defaults to 1 = Lahiri)
        #[arg(long, default_value_t = 1)]
        ayanamsa: i32,
        /// House system code (defaults to 'W')
        #[arg(long, default_value = "W")]
        hsys: String,
        /// Planet symbol style: vedic | western | both
        #[arg(long, default_value = "vedic")]
        symbols: String,
        /// Include sidereal Nakshatra & Pada tags on every body
        #[arg(long)]
        nakshatras: bool,
        /// Emit full JSON payload
        #[arg(long)]
        json: bool,
    },
}

pub fn handle_dasha_cli(args: DashaArgs) -> RecoveryResult<()> {
    match args.action {
        DashaSubcommand::Compute {
            jd,
            lat,
            lon,
            hsys,
            system,
            year_basis,
            seed,
            ayanamsa,
            at_jd,
            levels,
            span,
            json,
        } => {
            match dispatch_intent_traced(&Command::GetDashaTimeline {
                jd_ut: jd,
                lat,
                lon,
                hsys,
                system: Some(system),
                year_basis: Some(year_basis),
                seed: Some(seed),
                max_level: Some(levels.clamp(1, 5)),
                span_years: span,
                reference_jd_ut: at_jd,
                sidereal_ayanamsa: Some(ayanamsa),
                sidereal_config: None,
            }) {
                CommandResult::DashaTimeline { timeline } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&timeline).unwrap_or_default()
                        );
                    } else {
                        println!("=== PARABOLA {} ===", timeline.system_label);
                        println!(
                            "Birth UTC : {} (JD {:.5})",
                            timeline.birth_utc, timeline.birth_jd_ut
                        );
                        println!(
                            "Reference : {} (JD {:.5})",
                            timeline.reference_utc, timeline.reference_jd_ut
                        );
                        println!(
                            "Ayanamsa  : {} ({:.6}°) • Basis: {} ({:.6} d/yr)",
                            timeline.ayanamsa_name,
                            timeline.ayanamsa_deg,
                            timeline.year_basis,
                            timeline.days_per_year
                        );
                        println!(
                            "Nakshatra : {} Pada {} (Lord: {}, {:.2}% elapsed)",
                            timeline.nakshatra_name,
                            timeline.nakshatra_pada,
                            timeline.nakshatra_lord,
                            timeline.nakshatra_elapsed_pct
                        );
                        println!(
                            "Balance   : {} ({:.4} yr)",
                            timeline.birth_balance_display, timeline.birth_balance_years
                        );
                        println!("Active    : {}", timeline.active.summary_line);
                        if let Some(ref next_ad) = timeline.active.next_antardasha_shift {
                            println!(
                                "Next AD   : {} at {} (in {:.1}d)",
                                next_ad.path, next_ad.start_utc, next_ad.days_until
                            );
                        }
                        if let Some(ref next_md) = timeline.active.next_mahadasha_shift {
                            println!(
                                "Next MD   : {} at {} (in {:.1}d)",
                                next_md.path, next_md.start_utc, next_md.days_until
                            );
                        }
                        println!("\nMahadasha Schedule ({} periods):", timeline.mahadashas.len());
                        for md in &timeline.mahadashas {
                            let mark = if md.is_active { " *" } else { "" };
                            println!(
                                "  {:<18} {} -> {} ({:.2}y){}",
                                md.path, md.start_utc, md.end_utc, md.duration_years, mark
                            );
                            for ad in &md.subperiods {
                                let ad_mark = if ad.is_active { " *" } else { "" };
                                println!(
                                    "    {:<26} {} -> {} ({:.2}y){}",
                                    ad.path, ad.start_utc, ad.end_utc, ad.duration_years, ad_mark
                                );
                            }
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected Dasha timeline response"),
            }
        }
        DashaSubcommand::Chart {
            jd,
            lat,
            lon,
            style,
            ayanamsa,
            hsys,
            symbols,
            nakshatras,
            json,
        } => {
            match dispatch_intent_traced(&Command::GetChartAnalysis {
                jd_ut: jd,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa: Some(ayanamsa),
                body_ids: vec![],
                sidereal_config: None,
                options: None,
            }) {
                CommandResult::ChartAnalysis { analysis } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&analysis).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "{}",
                            crate::dasha::render_vedic_square_chart_text_with_options(
                                &analysis,
                                &style,
                                &symbols,
                                nakshatras,
                            )
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected chart analysis response"),
            }
        }
    }
}
