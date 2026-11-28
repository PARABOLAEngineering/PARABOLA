//! CLI handlers for `parabola sidereal ...` and `parabola laminar sidereal ...`.
//!
//! Routes all astronomical queries through the Aphelion Intent Bus (`execute_command_core` /
//! `dispatch_intent_traced`) so CLI, daemon, and Flutter GUI share one uniform execution layer.

use clap::{Args, Subcommand};
use laminar_one::sidereal::{
    Ayanamsha, JulianDate, NutationModel, PrecessionModel, ProjectionMethod, ReferenceFrame,
    SiderealConfig, SiderealPreset,
};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};

#[derive(Args, Debug, Clone)]
pub struct SiderealArgs {
    #[command(subcommand)]
    pub action: SiderealSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum LaminarSubcommand {
    /// Advanced sidereal engine inspection, comparison, diagnostics, and benchmarks
    Sidereal(SiderealArgs),
}

#[derive(Subcommand, Debug, Clone)]
pub enum SiderealSubcommand {
    /// List all supported ayanamshas, presets, reference frames, projections, and stellar anchors
    List {
        /// Output raw Intent Bus JSON
        #[arg(long)]
        json: bool,
    },
    /// Inspect an ayanamsha or short spec at a given Julian Date or Julian Year
    Inspect {
        /// Ayanamsha key or short spec (e.g. lahiri, fagan, true_citra, raman, kp, invariable, j2000)
        key: String,
        /// Universal Time Julian Date (defaults to J2000.0 = 2451545.0 unless --year or --now is given)
        #[arg(long, allow_hyphen_values = true)]
        jd: Option<f64>,
        /// Julian year epoch (e.g. 2026.5, -1300)
        #[arg(long, allow_hyphen_values = true)]
        year: Option<f64>,
        /// Use current UTC clock epoch
        #[arg(long)]
        now: bool,
        /// Override precession model (vondrak2011, iau2006, iau2000, iau1976, laskar1986)
        #[arg(long)]
        precession: Option<String>,
        /// Override nutation model (iau2000a, iau2000b, iau1980, none)
        #[arg(long)]
        nutation: Option<String>,
        /// Override reference frame (ecliptic_of_date, mean_ecliptic, j2000, b1950, invariable, exp_invariable, galactic)
        #[arg(long)]
        frame: Option<String>,
        /// Override projection method (traditional, ecliptic_date, epoch_t0, fixed_star, invariable)
        #[arg(long)]
        projection: Option<String>,
        /// Allow extrapolated epochs beyond documented bounds
        #[arg(long)]
        allow_extrapolated: bool,
        /// Output raw Intent Bus JSON
        #[arg(long)]
        json: bool,
    },
    /// Compare multiple sidereal configurations side-by-side at an epoch and optional drift sweep
    Compare {
        /// Comma-separated short specs or ayanamsha keys (e.g. lahiri,fagan,true_citra,invariable)
        #[arg(long, default_value = "lahiri,fagan,true_citra,invariable")]
        configs: String,
        /// Universal Time Julian Date (defaults to J2000.0 unless --year or --now is given)
        #[arg(long, allow_hyphen_values = true)]
        jd: Option<f64>,
        /// Julian year epoch
        #[arg(long, allow_hyphen_values = true)]
        year: Option<f64>,
        /// Use current UTC clock epoch
        #[arg(long)]
        now: bool,
        /// Comma-separated legacy ephemeris body IDs (defaults to Parabola standard planets)
        #[arg(long)]
        bodies: Option<String>,
        /// Optional drift sweep START_YEAR:END_YEAR[:STEPS] (e.g. -1000:2500:36)
        #[arg(long, allow_hyphen_values = true)]
        sweep: Option<String>,
        /// Output raw Intent Bus JSON
        #[arg(long)]
        json: bool,
    },
    /// Show detailed metadata and valid epoch bounds for all precession and nutation models
    Models {
        /// Output raw Intent Bus JSON
        #[arg(long)]
        json: bool,
    },
    /// Compute full provenance diagnostics and reproducibility fingerprint for a sidereal config
    Diagnostics {
        /// Ayanamsha key or short spec (e.g. lahiri, modern, invariable, spica)
        #[arg(long, default_value = "modern")]
        spec: String,
        /// Universal Time Julian Date (defaults to J2000.0)
        #[arg(long, allow_hyphen_values = true)]
        jd: Option<f64>,
        /// Julian year epoch
        #[arg(long, allow_hyphen_values = true)]
        year: Option<f64>,
        /// Use current UTC clock epoch
        #[arg(long)]
        now: bool,
        #[arg(long)]
        precession: Option<String>,
        #[arg(long)]
        nutation: Option<String>,
        #[arg(long)]
        frame: Option<String>,
        #[arg(long)]
        projection: Option<String>,
        #[arg(long)]
        allow_extrapolated: bool,
        /// Output raw Intent Bus JSON
        #[arg(long)]
        json: bool,
    },
    /// Run the 7-workload Laminar One sidereal throughput & microbenchmark suite
    Benchmark {
        /// Output raw Intent Bus JSON
        #[arg(long)]
        json: bool,
    },
}

fn resolve_epoch_jd(jd: Option<f64>, year: Option<f64>, now: bool) -> f64 {
    if let Some(j) = jd {
        j
    } else if now {
        crate::ops::utc_now_jd()
    } else if let Some(y) = year {
        JulianDate::from_julian_year(y).to_f64()
    } else {
        2451545.0
    }
}

fn parse_precession(raw: &str) -> Result<PrecessionModel, String> {
    match raw.trim().to_ascii_lowercase().replace('-', "_").as_str() {
        "vondrak" | "vondrak2011" => Ok(PrecessionModel::Vondrak2011),
        "iau2006" | "p03" => Ok(PrecessionModel::Iau2006),
        "iau2000" => Ok(PrecessionModel::Iau2000),
        "iau1976" | "legacy_iau1976" | "legacy" => Ok(PrecessionModel::LegacyIau1976),
        "laskar" | "laskar1986" => Ok(PrecessionModel::Laskar1986),
        other => Err(format!(
            "Unknown precession model '{other}' (expected vondrak2011, iau2006, iau2000, iau1976, laskar1986)"
        )),
    }
}

fn parse_nutation(raw: &str) -> Result<NutationModel, String> {
    match raw.trim().to_ascii_lowercase().replace('-', "_").as_str() {
        "iau2000a" | "2000a" => Ok(NutationModel::Iau2000A),
        "iau2000b" | "2000b" => Ok(NutationModel::Iau2000B),
        "iau1980" | "1980" => Ok(NutationModel::Iau1980),
        "none" | "zero" => Ok(NutationModel::None),
        other => Err(format!(
            "Unknown nutation model '{other}' (expected iau2000a, iau2000b, iau1980, none)"
        )),
    }
}

fn parse_frame(raw: &str) -> Result<ReferenceFrame, String> {
    match raw.trim().to_ascii_lowercase().replace('-', "_").as_str() {
        "ecliptic_of_date" | "date" | "true" => Ok(ReferenceFrame::EclipticOfDate),
        "mean_ecliptic" | "mean" | "mean_ecliptic_of_date" => Ok(ReferenceFrame::MeanEclipticOfDate),
        "j2000" => Ok(ReferenceFrame::J2000),
        "b1950" => Ok(ReferenceFrame::B1950),
        "invariable" | "ssy_plane" | "solar_system_invariable" => {
            Ok(ReferenceFrame::SolarSystemInvariable)
        }
        "exp_invariable" | "instantaneous_invariable" => {
            Ok(ReferenceFrame::ExperimentalInstantaneousInvariable)
        }
        "galactic" => Ok(ReferenceFrame::Galactic),
        other => {
            if let Some(rest) = other.strip_prefix("epoch:") {
                let jd_val: f64 = rest
                    .parse()
                    .map_err(|_| format!("Invalid fixed epoch JD in '{other}'"))?;
                return Ok(ReferenceFrame::FixedEpoch(JulianDate::from_f64(jd_val)));
            }
            Err(format!(
                "Unknown reference frame '{other}' (expected ecliptic_of_date, mean_ecliptic, j2000, b1950, invariable, exp_invariable, galactic, or epoch:<JD>)"
            ))
        }
    }
}

fn parse_projection(raw: &str) -> Result<ProjectionMethod, String> {
    match raw.trim().to_ascii_lowercase().replace('-', "_").as_str() {
        "traditional" | "sub" | "subtraction" => {
            Ok(ProjectionMethod::TraditionalAyanamshaSubtraction)
        }
        "ecliptic_date" | "consistent" => Ok(ProjectionMethod::EclipticOfDateConsistent),
        "epoch_t0" | "t0" | "fixed_epoch" => Ok(ProjectionMethod::ReferenceEpochProjection),
        "fixed_star" | "star" => Ok(ProjectionMethod::FixedStarBound),
        "invariable" | "ssy_plane" => Ok(ProjectionMethod::SolarSystemPlaneProjection),
        other => Err(format!(
            "Unknown projection method '{other}' (expected traditional, ecliptic_date, epoch_t0, fixed_star, invariable)"
        )),
    }
}

fn build_cli_config(
    spec_or_key: &str,
    precession: Option<&str>,
    nutation: Option<&str>,
    frame: Option<&str>,
    projection: Option<&str>,
    allow_extrapolated: bool,
) -> Result<SiderealConfig, String> {
    let mut cfg = if let Some(ay) = Ayanamsha::parse_key(spec_or_key) {
        SiderealConfig::from_preset(SiderealPreset::ModernIau2006A, ay)
    } else {
        SiderealConfig::from_short_spec(spec_or_key).map_err(|e| e.to_string())?
    };
    if let Some(p) = precession {
        cfg.precession = parse_precession(p)?;
    }
    if let Some(n) = nutation {
        cfg.nutation = parse_nutation(n)?;
    }
    if let Some(f) = frame {
        cfg.frame = parse_frame(f)?;
        match cfg.frame {
            ReferenceFrame::J2000 | ReferenceFrame::B1950 | ReferenceFrame::FixedEpoch(_) => {
                if projection.is_none() {
                    cfg.projection = ProjectionMethod::ReferenceEpochProjection;
                }
                if nutation.is_none() {
                    cfg.nutation = NutationModel::None;
                }
            }
            ReferenceFrame::MeanEclipticOfDate => {
                if nutation.is_none() {
                    cfg.nutation = NutationModel::None;
                }
            }
            ReferenceFrame::SolarSystemInvariable
            | ReferenceFrame::ExperimentalInstantaneousInvariable => {
                if projection.is_none() {
                    cfg.projection = ProjectionMethod::SolarSystemPlaneProjection;
                }
            }
            _ => {}
        }
    }
    if let Some(pr) = projection {
        cfg.projection = parse_projection(pr)?;
    }
    cfg.allow_extrapolated_epochs = allow_extrapolated;
    Ok(cfg)
}

fn parse_body_ids_csv(raw: Option<&str>) -> Result<Vec<i32>, String> {
    let Some(text) = raw else {
        return Ok(Vec::new());
    };
    let mut ids = Vec::new();
    for tok in text.split(',').map(str::trim).filter(|s| !s.is_empty()) {
        let id = crate::bodies::parse_body_spec(tok)
            .map_err(|_| format!("Invalid body spec '{tok}' in --bodies"))?;
        if !ids.contains(&id) {
            ids.push(id);
        }
    }
    Ok(ids)
}

fn parse_sweep(raw: Option<&str>) -> Result<(Option<f64>, Option<f64>, Option<usize>), String> {
    let Some(text) = raw else {
        return Ok((None, None, None));
    };
    let parts: Vec<&str> = text.split(':').map(str::trim).collect();
    if parts.len() < 2 || parts.len() > 3 {
        return Err("Invalid --sweep format (expected START_YEAR:END_YEAR[:STEPS])".to_string());
    }
    let start: f64 = parts[0]
        .parse()
        .map_err(|_| format!("Invalid sweep start year '{}'", parts[0]))?;
    let end: f64 = parts[1]
        .parse()
        .map_err(|_| format!("Invalid sweep end year '{}'", parts[1]))?;
    let steps = if parts.len() == 3 {
        Some(
            parts[2]
                .parse::<usize>()
                .map_err(|_| format!("Invalid sweep steps '{}'", parts[2]))?,
        )
    } else {
        None
    };
    Ok((Some(start), Some(end), steps))
}

fn print_json(res: &CommandResult) -> RecoveryResult<()> {
    println!("{}", serde_json::to_string_pretty(res).unwrap_or_default());
    if let CommandResult::Error { reason } = res {
        cli_err(reason.clone())
    } else {
        RecoveryResult::Success(())
    }
}

pub fn handle_sidereal_cli(args: SiderealArgs) -> RecoveryResult<()> {
    match args.action {
        SiderealSubcommand::List { json } => {
            let res = dispatch_intent_traced(&Command::GetSiderealCatalog { ayanamsha: None });
            if json {
                return print_json(&res);
            }
            match res {
                CommandResult::SiderealCatalog {
                    presets,
                    ayanamshas,
                    reference_frames,
                    projection_methods,
                    stellar_anchors,
                    ..
                } => {
                    println!("=== PARABOLA / Laminar One Sidereal Presets ===");
                    for p in &presets {
                        println!("  • {:<26} {} — {}", p.id, p.label, p.summary);
                    }
                    println!("\n=== Ayanamsha Zero Points ({}) ===", ayanamshas.len());
                    for a in &ayanamshas {
                        println!(
                            "  [{:<22}] #{}  {:<28} {}",
                            a.key,
                            a.preset_id.map(|v| format!("{v:02}")).unwrap_or_else(|| "--".into()),
                            a.name,
                            a.description
                        );
                    }
                    println!("\n=== Reference Frames ({}) ===", reference_frames.len());
                    for f in &reference_frames {
                        println!("  • {:<34} {}", f.id, f.description);
                    }
                    println!("\n=== Projection Methods ({}) ===", projection_methods.len());
                    for pm in &projection_methods {
                        println!("  • {:<34} {}", pm.id, pm.description);
                    }
                    println!("\n=== Fixed-Star Reference Anchors ({}) ===", stellar_anchors.len());
                    for s in &stellar_anchors {
                        println!("  • {:<22} {} ({})", s.key, s.common_name, s.bayer_designation);
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => RecoveryResult::Success(()),
            }
        }

        SiderealSubcommand::Models { json } => {
            let res = dispatch_intent_traced(&Command::GetSiderealCatalog { ayanamsha: None });
            if json {
                return print_json(&res);
            }
            match res {
                CommandResult::SiderealCatalog {
                    precession_models,
                    nutation_models,
                    ..
                } => {
                    println!("=== Precession Models ({}) ===", precession_models.len());
                    for pm in &precession_models {
                        println!(
                            "  • {:<16} [{} .. {} yr]  {}",
                            pm.id, pm.valid_from_year, pm.valid_until_year, pm.name
                        );
                        println!("      Citation : {}", pm.citation);
                        println!("      Nutation : {}  |  Notes: {}", pm.recommended_nutation, pm.notes);
                    }
                    println!("\n=== Nutation Models ({}) ===", nutation_models.len());
                    for nm in &nutation_models {
                        println!(
                            "  • {:<16} {} terms (~{:.6}\") — Compatible: {}",
                            nm.id,
                            nm.term_count,
                            nm.accuracy_arcsec,
                            nm.compatible_precession.join(", ")
                        );
                        println!("      Notes    : {}", nm.notes);
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => RecoveryResult::Success(()),
            }
        }

        SiderealSubcommand::Inspect {
            key,
            jd,
            year,
            now,
            precession,
            nutation,
            frame,
            projection,
            allow_extrapolated,
            json,
        } => {
            let jd_ut = resolve_epoch_jd(jd, year, now);
            let cfg_opt = if precession.is_some()
                || nutation.is_some()
                || frame.is_some()
                || projection.is_some()
                || allow_extrapolated
            {
                match build_cli_config(
                    &key,
                    precession.as_deref(),
                    nutation.as_deref(),
                    frame.as_deref(),
                    projection.as_deref(),
                    allow_extrapolated,
                ) {
                    Ok(c) => Some(c),
                    Err(e) => return cli_err(e),
                }
            } else {
                None
            };
            let res = dispatch_intent_traced(&Command::InspectSiderealAyanamsha {
                key,
                jd_ut: Some(jd_ut),
                config: cfg_opt,
            });
            if json {
                return print_json(&res);
            }
            match res {
                CommandResult::SiderealAyanamshaInspection {
                    metadata,
                    jd_ut,
                    utc_datetime,
                    ayanamsha_deg,
                    ayanamsha_dms,
                    diagnostics,
                    ..
                } => {
                    println!("=== Ayanamsha Inspection: {} ===", metadata.name);
                    println!("  Key         : {}", metadata.key);
                    println!("  Epoch       : JD {:.6} ({})", jd_ut, utc_datetime);
                    println!("  Value       : {:.8}° ({})", ayanamsha_deg, ayanamsha_dms);
                    println!("  Frame       : {}", diagnostics.reference_frame);
                    println!("  Projection  : {}", diagnostics.projection_method);
                    println!("  Precession  : {}", diagnostics.precession_model.name);
                    println!("  Nutation    : {}", diagnostics.nutation_model);
                    println!("  Ephemeris   : {} ({})", diagnostics.ephemeris, diagnostics.de_file_identifier);
                    println!("  Ortho Error : {:.3e} (det={:.15})", diagnostics.matrix_orthogonality_error, diagnostics.matrix_determinant);
                    println!("  Fingerprint : {}", diagnostics.reproducibility_fingerprint);
                    if !diagnostics.warnings.is_empty() {
                        println!("  Warnings    : {}", diagnostics.warnings.join(" | "));
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => RecoveryResult::Success(()),
            }
        }

        SiderealSubcommand::Compare {
            configs,
            jd,
            year,
            now,
            bodies,
            sweep,
            json,
        } => {
            let jd_ut = resolve_epoch_jd(jd, year, now);
            let specs: Vec<String> = configs
                .split([',', ';'])
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .collect();
            let body_ids = match parse_body_ids_csv(bodies.as_deref()) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let (sweep_start_year, sweep_end_year, sweep_steps) = match parse_sweep(sweep.as_deref()) {
                Ok(t) => t,
                Err(e) => return cli_err(e),
            };
            let res = dispatch_intent_traced(&Command::CompareSiderealConfigs {
                jd_ut,
                configs: Vec::new(),
                specs,
                body_ids,
                sweep_start_year,
                sweep_end_year,
                sweep_steps,
            });
            if json {
                return print_json(&res);
            }
            match res {
                CommandResult::SiderealComparison {
                    jd_ut,
                    utc_datetime,
                    configs,
                    body_rows,
                    ayanamsha_drift_series,
                } => {
                    println!("=== Sidereal Comparison at JD {:.6} ({}) ===", jd_ut, utc_datetime);
                    for c in &configs {
                        println!(
                            "  [C{}] {:<34} Aya={:.6}° ({})  [{}]",
                            c.index, c.label, c.ayanamsha_deg, c.ayanamsha_dms, c.fingerprint
                        );
                    }
                    println!();
                    for row in &body_rows {
                        println!("{} (Tropical {:.4}°):", row.name, row.tropical_lon_deg);
                        for cell in &row.entries {
                            println!(
                                "  C{}: {:02}°{:02}'{:02}\" {:<11} ({:>8.4}°)  {} P{} • {}  ΔLon={:+.4}°  Sep={:.2}\"",
                                cell.config_index,
                                cell.deg,
                                cell.min,
                                cell.sec,
                                cell.sign_name,
                                cell.lon_deg,
                                cell.nakshatra,
                                cell.nakshatra_pada,
                                cell.nakshatra_lord,
                                cell.delta_lon_from_base_deg,
                                cell.angular_sep_from_base_arcsec
                            );
                        }
                    }
                    if !ayanamsha_drift_series.is_empty() {
                        println!("\n=== Drift Sweep ({} series) ===", ayanamsha_drift_series.len());
                        for ds in &ayanamsha_drift_series {
                            let first = ds.ayanamsha_deg.first().and_then(|v| *v);
                            let last = ds.ayanamsha_deg.last().and_then(|v| *v);
                            println!(
                                "  [C{}] {}..{} yr -> start={:.4?}° end={:.4?}°",
                                ds.config_index,
                                ds.years.first().copied().unwrap_or(0.0),
                                ds.years.last().copied().unwrap_or(0.0),
                                first,
                                last
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => RecoveryResult::Success(()),
            }
        }

        SiderealSubcommand::Diagnostics {
            spec,
            jd,
            year,
            now,
            precession,
            nutation,
            frame,
            projection,
            allow_extrapolated,
            json,
        } => {
            let jd_ut = resolve_epoch_jd(jd, year, now);
            let cfg = match build_cli_config(
                &spec,
                precession.as_deref(),
                nutation.as_deref(),
                frame.as_deref(),
                projection.as_deref(),
                allow_extrapolated,
            ) {
                Ok(c) => c,
                Err(e) => return cli_err(e),
            };
            let res = dispatch_intent_traced(&Command::GetSiderealDiagnostics { jd_ut, config: cfg });
            if json {
                return print_json(&res);
            }
            match res {
                CommandResult::SiderealDiagnostics { report } => {
                    println!("=== Laminar One Sidereal Diagnostics ===");
                    println!("  Ephemeris   : {} v{} ({}, {})", report.ephemeris, report.ephemeris_version, report.de_file_identifier, report.de_epoch_range);
                    println!("  Precession  : {}", report.precession_model.name);
                    println!("  Nutation    : {}", report.nutation_model);
                    println!("  Frame Bias  : {}", report.frame_bias_model);
                    println!("  Ayanamsha   : {} ({:.8}° / {:.8} rad)", report.ayanamsha.name, report.ayanamsha_deg, report.ayanamsha_rad);
                    println!("  Ref Frame   : {}", report.reference_frame);
                    println!("  Projection  : {}", report.projection_method);
                    println!("  Epoch Bound : {}", report.supported_epoch_range);
                    println!("  Matrix Ortho: ||R^T R - I|| = {:.3e}  det(R) = {:.15}", report.matrix_orthogonality_error, report.matrix_determinant);
                    println!("  Fingerprint : {}", report.reproducibility_fingerprint);
                    if !report.warnings.is_empty() {
                        println!("  Warnings    : {}", report.warnings.join(" | "));
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => RecoveryResult::Success(()),
            }
        }

        SiderealSubcommand::Benchmark { json } => {
            let res = dispatch_intent_traced(&Command::RunSiderealBenchmark);
            if json {
                return print_json(&res);
            }
            match res {
                CommandResult::SiderealBenchmark { suite } => {
                    println!("=== Laminar One Sidereal Benchmark Suite ===");
                    println!(
                        "  {:<48} {:>10} {:>10} {:>12} {:>14}",
                        "Workload", "Iters", "Total ms", "ns/op", "ops/sec"
                    );
                    for b in &suite.benchmarks {
                        println!(
                            "  {:<48} {:>10} {:>10.3} {:>12.1} {:>14.0}",
                            b.name, b.iterations, b.total_ms, b.per_op_ns, b.throughput_ops_sec
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => RecoveryResult::Success(()),
            }
        }
    }
}
