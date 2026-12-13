//! CLI subcommands for Unified Multi-Format Document Export (`parabola export ...`).
//! Exports charts, Cases, ZR reports, ACG maps, Year Ephemeris, Arabic Parts,
//! Fixed Stars, and `.pcalc.json` calculations across `txt`, `csv`, `json`,
//! `md`, `html`, `pcalc.json`, and `.parabola` bundle formats.

use chrono::{Datelike, NaiveDate, NaiveDateTime, Timelike};
use clap::{Args, Subcommand};
use laminar_one::bindings::{SE_GREG_CAL, swe_julday};

use crate::error::{RecoveryResult, io_err as cli_err};
use crate::intent::{Command, CommandResult};

#[derive(Args, Debug, Clone)]
pub struct ExportArgs {
    #[command(subcommand)]
    pub action: ExportSubcommand,
}

#[derive(Args, Debug, Clone)]
pub struct ExportCommonOpts {
    /// Export format: txt, csv, json, md, html, pcalc, parabola
    #[arg(long, short = 'f', default_value = "md")]
    pub format: String,
    /// Optional Case ID
    #[arg(long)]
    pub case: Option<String>,
    /// Optional Item ID (chart_id or calc_id)
    #[arg(long)]
    pub item: Option<String>,
    /// Explicit Julian Day (UT)
    #[arg(long)]
    pub jd: Option<f64>,
    /// ISO UTC datetime (YYYY-MM-DDTHH:MM:SS or YYYY-MM-DD)
    #[arg(long)]
    pub datetime: Option<String>,
    /// Observer latitude (degrees N)
    #[arg(long, allow_hyphen_values = true)]
    pub lat: Option<f64>,
    /// Observer longitude (degrees E)
    #[arg(long, allow_hyphen_values = true)]
    pub lon: Option<f64>,
    /// House system code (W, P, K, B, C, etc.)
    #[arg(long)]
    pub hsys: Option<String>,
    /// Optional sidereal ayanamsa ID
    #[arg(long)]
    pub sidereal: Option<i32>,
    /// Report title override
    #[arg(long)]
    pub title: Option<String>,
    /// Calendar year for ephemeris export
    #[arg(long)]
    pub year: Option<i32>,
    /// Hermetic Lot index for ZR export (0=Fortune, 1=Spirit, ...)
    #[arg(long)]
    pub lot: Option<u8>,
    /// Optional Vedic divisional chart code (`D1`–`D150`, e.g. `D9`, `D10`, `D150`)
    #[arg(long)]
    pub varga: Option<String>,
    /// Destination file path (omit to preview on stdout or emit JSON payload)
    #[arg(long, short = 'o')]
    pub output: Option<String>,
    /// Emit structured ExportedDocumentPayload JSON (including base64 bytes & BLAKE3 hash)
    #[arg(long)]
    pub json: bool,
}

#[derive(Subcommand, Debug, Clone)]
pub enum ExportSubcommand {
    /// List supported artifact kinds and file formats
    Formats,
    /// Export a chart analysis (`txt`, `csv`, `json`, `md`, `html`, `parabola`)
    Chart(ExportCommonOpts),
    /// Export a full Investigation Case (`json`, `md`, `html`, `parabola`)
    Case(ExportCommonOpts),
    /// Export a saved `.pcalc.json` calculation (`pcalc`, `json`, `csv`, `md`, `html`)
    Calculation(ExportCommonOpts),
    /// Export Zodiacal Releasing periods (`txt`, `csv`, `json`, `md`, `html`)
    Zr(ExportCommonOpts),
    /// Export Astro*Carto*Graphy map report (`txt`, `csv`, `json`, `md`, `html`)
    Acg(ExportCommonOpts),
    /// Export a full-year ephemeris table (`txt`, `csv`, `json`, `md`, `html`)
    Ephemeris(ExportCommonOpts),
    /// Export Arabic Parts (`txt`, `csv`, `json`, `md`, `html`)
    Parts(ExportCommonOpts),
    /// Export Fixed Stars conjunctions (`txt`, `csv`, `json`, `md`, `html`)
    Stars(ExportCommonOpts),
}

fn resolve_jd(jd: Option<f64>, datetime: Option<&str>) -> Result<Option<f64>, String> {
    if jd.is_some() {
        return Ok(jd);
    }
    let Some(raw) = datetime.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(None);
    };
    if let Ok(dt) = NaiveDateTime::parse_from_str(raw, "%Y-%m-%dT%H:%M:%S") {
        let hour = dt.hour() as f64 + dt.minute() as f64 / 60.0 + dt.second() as f64 / 3600.0;
        let v = unsafe { swe_julday(dt.year(), dt.month() as i32, dt.day() as i32, hour, SE_GREG_CAL as i32) };
        return Ok(Some(v));
    }
    if let Ok(d) = NaiveDate::parse_from_str(raw, "%Y-%m-%d") {
        let v = unsafe { swe_julday(d.year(), d.month() as i32, d.day() as i32, 12.0, SE_GREG_CAL as i32) };
        return Ok(Some(v));
    }
    Err(format!(
        "Invalid --datetime '{raw}'. Use YYYY-MM-DDTHH:MM:SS or YYYY-MM-DD"
    ))
}

fn run_export(kind: &str, opts: ExportCommonOpts) -> RecoveryResult<()> {
    let resolved_jd = match resolve_jd(opts.jd, opts.datetime.as_deref()) {
        Ok(v) => v,
        Err(e) => return cli_err(e),
    };
    let cmd = Command::ExportDocument {
        artifact_kind: kind.to_string(),
        format: opts.format,
        case_id: opts.case,
        item_id: opts.item,
        jd_ut: resolved_jd,
        lat: opts.lat,
        lon: opts.lon,
        hsys: opts.hsys,
        sidereal_ayanamsa: opts.sidereal,
        title: opts.title,
        year: opts.year,
        lot_index: opts.lot,
        varga_division: opts.varga,
        output_path: opts.output,
    };
    crate::cli_dispatch!(
        &cmd,
        CommandResult::DocumentExported { document } => {
            crate::error::print_json_or(opts.json, &document, |doc| {
                if let Some(path) = &doc.written_path {
                    println!(
                        "Exported {} [{}] -> {} ({} bytes, blake3={})",
                        doc.artifact_kind, doc.format, path, doc.size_bytes, doc.blake3_hash8
                    );
                } else {
                    println!(
                        "# {} [{}] ({} bytes, blake3={})\n{}",
                        doc.filename, doc.format, doc.size_bytes, doc.blake3_hash8, doc.text_preview
                    );
                }
            });
        },
        "Unexpected ExportDocument response"
    )
}

pub fn handle_export_cli(args: ExportArgs) -> RecoveryResult<()> {
    match args.action {
        ExportSubcommand::Formats => {
            println!("Artifact kinds: chart, case, calculation, zr, acg, ephemeris, parts, stars");
            println!("Formats:        txt, csv, json, md, html, pcalc.json, parabola");
            RecoveryResult::Success(())
        }
        ExportSubcommand::Chart(opts) => run_export("chart", opts),
        ExportSubcommand::Case(opts) => run_export("case", opts),
        ExportSubcommand::Calculation(opts) => run_export("calculation", opts),
        ExportSubcommand::Zr(opts) => run_export("zr", opts),
        ExportSubcommand::Acg(opts) => run_export("acg", opts),
        ExportSubcommand::Ephemeris(opts) => run_export("ephemeris", opts),
        ExportSubcommand::Parts(opts) => run_export("parts", opts),
        ExportSubcommand::Stars(opts) => run_export("stars", opts),
    }
}
