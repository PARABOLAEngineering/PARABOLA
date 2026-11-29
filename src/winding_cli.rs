//! CLI subcommand for continuous watch-hand chart winding
//! (`parabola wind ...`).

use clap::Args;
use laminar_one::bindings::{SE_GREG_CAL, swe_revjul};

use crate::bodies::{KNOWN_BODIES, body_name};
use crate::cases::CaseChartInput;
use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::timeline::parse_flexible_timeline_date;
use crate::winding::{TransitRingRequest, WindChartRequest};

#[derive(Args)]
pub struct WindArgs {
    /// Starting date, year, "now", "J2000", or Julian Day
    #[arg(long, allow_hyphen_values = true, default_value = "now")]
    pub jd: String,
    /// Planet/body ID (e.g. 1) or name (e.g. moon, mars, saturn, "mean node")
    #[arg(long, default_value = "moon")]
    pub planet: String,
    /// Signed unwrapped drag delta in degrees (+ CCW through signs, - CW)
    #[arg(long, allow_hyphen_values = true)]
    pub delta: f64,
    /// Geographic latitude (default: Greenwich 51.4779)
    #[arg(long, allow_hyphen_values = true, default_value_t = 51.4779)]
    pub lat: f64,
    /// Geographic longitude (default: Greenwich -0.0015)
    #[arg(long, allow_hyphen_values = true, default_value_t = -0.0015)]
    pub lon: f64,
    /// House system code (W, P, K, E, R, C, B, O)
    #[arg(long, default_value = "W")]
    pub hsys: String,
    /// Wind a houseless General Sky dial (ignores lat/lon and houses)
    #[arg(long)]
    pub houseless: bool,
    /// Attach the wound moment as an outer transit ring on the original --jd chart
    #[arg(long)]
    pub as_transit_ring: bool,
    /// Optional label for the outer transit ring / saved chart
    #[arg(long)]
    pub ring_label: Option<String>,
    /// Optional Vault Case ID to persist the wound transit chart into
    #[arg(long)]
    pub save_case: Option<String>,
    /// Emit machine-readable JSON output
    #[arg(long)]
    pub json: bool,
}

fn resolve_body_id(raw: &str) -> Result<i32, String> {
    let trimmed = raw.trim();
    if let Ok(id) = trimmed.parse::<i32>() {
        return Ok(id);
    }
    let needle = trimmed.to_ascii_lowercase().replace(['_', '-'], " ");
    for b in KNOWN_BODIES {
        if b.name.to_ascii_lowercase() == needle {
            return Ok(b.id);
        }
    }
    if needle == "node" || needle == "north node" || needle == "rahu" {
        return Ok(10);
    }
    Err(format!(
        "Unknown celestial body '{raw}'. Pass a numeric body ID or name (e.g. sun, moon, mars, jupiter, saturn, pluto)."
    ))
}

pub fn handle_wind_cli(args: WindArgs) -> RecoveryResult<()> {
    let start_jd_ut = match parse_flexible_timeline_date(&args.jd) {
        Ok(v) => v,
        Err(e) => return cli_err(e),
    };
    let planet_id = match resolve_body_id(&args.planet) {
        Ok(v) => v,
        Err(e) => return cli_err(e),
    };
    let hsys_copy = args.hsys.clone();
    let request = WindChartRequest {
        start_jd_ut,
        planet_id,
        delta_lon_deg: args.delta,
        has_location: !args.houseless,
        lat: args.lat,
        lon: args.lon,
        hsys: args.hsys,
        sidereal_ayanamsa: None,
        sidereal_config: None,
        body_ids: Vec::new(),
        cached_rate_deg_per_day: None,
        prev_jd_ut: None,
        chart_options: None,
    };

    match dispatch_intent_traced(&Command::WindChartByAngle { request }) {
        CommandResult::WoundChart { result } => {
            let mut ring_out = None;
            if args.as_transit_ring {
                let ring_req = TransitRingRequest {
                    base_jd_ut: start_jd_ut,
                    transit_jd_ut: result.analysis.jd_ut,
                    has_location: !args.houseless,
                    lat: args.lat,
                    lon: args.lon,
                    hsys: hsys_copy.clone(),
                    transit_lat: None,
                    transit_lon: None,
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    body_ids: Vec::new(),
                    chart_options: None,
                    ring_label: args.ring_label.clone(),
                };
                match dispatch_intent_traced(&Command::BuildTransitRing { request: ring_req }) {
                    CommandResult::TransitRingBuilt { result: ring_res } => {
                        ring_out = Some(*ring_res);
                    }
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected response building transit ring"),
                }
            }

            let mut saved_case_id: Option<String> = None;
            if let Some(case_id) = args.save_case.as_deref().map(str::trim).filter(|s| !s.is_empty())
            {
                let mut y = 2000i32;
                let mut m = 1i32;
                let mut d = 1i32;
                let mut h_dec = 0.0f64;
                unsafe {
                    swe_revjul(
                        result.analysis.jd_ut,
                        SE_GREG_CAL as i32,
                        &mut y,
                        &mut m,
                        &mut d,
                        &mut h_dec,
                    );
                }
                let total_secs = (h_dec.max(0.0) * 3600.0).round() as u32;
                let hh = (total_secs / 3600).min(23);
                let mm = (total_secs % 3600) / 60;
                let ss = total_secs % 60;
                let chart_label = args
                    .ring_label
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string)
                    .unwrap_or_else(|| format!("Transit • {}", result.analysis.utc_datetime));

                let chart_input = CaseChartInput {
                    label: chart_label,
                    role: "transit".to_string(),
                    year: y,
                    month: Some(m.clamp(1, 12) as u32),
                    day: Some(d.clamp(1, 31) as u32),
                    time_type: "EXACT".to_string(),
                    time_str: Some(format!("{hh:02}:{mm:02}:{ss:02}")),
                    timezone: Some("UTC".to_string()),
                    lat: (!args.houseless).then_some(args.lat),
                    lon: (!args.houseless).then_some(args.lon),
                    hsys: hsys_copy,
                    jd_ut_override: Some(result.analysis.jd_ut),
                    utc_offset_hours: Some(0.0),
                    source_format: Some("parabola_wound_transit_ring".to_string()),
                    ..Default::default()
                };
                match dispatch_intent_traced(&Command::UpsertCaseChart {
                    case_id: case_id.to_string(),
                    chart: chart_input,
                }) {
                    CommandResult::CaseDetail { case } => {
                        saved_case_id = Some(case.id);
                    }
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected response saving wound chart to case"),
                }
            }

            if args.json {
                if ring_out.is_some() || saved_case_id.is_some() {
                    let payload = serde_json::json!({
                        "woundChart": result,
                        "transitRing": ring_out,
                        "savedCaseId": saved_case_id,
                    });
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&payload).unwrap_or_default()
                    );
                } else {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&result).unwrap_or_default()
                    );
                }
            } else {
                println!("=== PARABOLA Watch-Hand Wind ===");
                println!(
                    "Body:   {} (#{}) | Delta: {:+.2}° | Rate: {:+.4}°/day{}",
                    body_name(result.planet_id),
                    result.planet_id,
                    result.delta_lon_deg,
                    result.effective_rate_deg_per_day,
                    if result.exact_finger_locked {
                        " [finger-locked]"
                    } else {
                        " [smooth linear]"
                    }
                );
                println!(
                    "Result: {} (JD {:.5})",
                    result.analysis.utc_datetime, result.analysis.jd_ut
                );
                if result.has_houses && result.analysis.cusps.len() >= 13 {
                    println!(
                        "Angles: ASC {:.2}° | MC {:.2}° (Houses: {})",
                        result.analysis.asc, result.analysis.mc, result.analysis.hsys
                    );
                } else {
                    println!("Angles: Houseless General Sky");
                }
                for p in &result.analysis.planets {
                    let rx = if p.is_retrograde { " Rx" } else { "" };
                    let h = if result.has_houses && p.house > 0 {
                        format!(" [H{}]", p.house)
                    } else {
                        String::new()
                    };
                    println!(
                        "  {:<11} {:02}°{:02}'{:02}\" {}{}{}",
                        p.name, p.deg, p.min, p.sec, p.sign_name, rx, h
                    );
                }
                if let Some(ring) = ring_out {
                    println!("\n=== Outer Transit Ring: {} ===", ring.ring_label);
                    println!(
                        "Inner Natal: {} | Outer Transit: {}",
                        ring.base_utc_datetime, ring.transit_utc_datetime
                    );
                    if !ring.transit_in_base_houses.is_empty() {
                        println!("Transiting Bodies in Natal Houses:");
                        for pl in &ring.transit_in_base_houses {
                            println!("  {:<11} {:<11} [Natal H{}]", pl.body_name, pl.sign_name, pl.house);
                        }
                    }
                    println!("Top Transit-to-Natal Cross-Aspects:");
                    for asp in ring.cross_aspects.iter().take(15) {
                        let motion = if asp.is_applying { "applying" } else { "separating" };
                        println!(
                            "  {} (T) {} {} (N)  orb {:.2}° ({})",
                            asp.body_a, asp.aspect_name, asp.body_b, asp.orb_deg, motion
                        );
                    }
                }
                if let Some(cid) = saved_case_id {
                    println!("\nSaved wound transit chart to Vault Case '{cid}'.");
                }
            }
            RecoveryResult::Success(())
        }
        CommandResult::Error { reason } => cli_err(reason),
        _ => cli_err("Unexpected response winding chart"),
    }
}
