use crate::zodiac::Sign;
use crate::zr::compute_zr;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::Command;

use chrono::{DateTime, NaiveDate, NaiveDateTime, Utc};
use chrono_tz::Tz;
use serde::{Deserialize, Serialize};

use crate::acg::{self, AcgConfig, CityRecord, PlanetAngle};
use crate::error::RecoveryResult;
use crate::export::{self, ExportFormat};
use crate::location::{self, Location};
use crate::location::{AllCities, LOCATIONS_DB, LocationProxy};
use crate::lunations::{
    EphemerisConfig as LunationConfig, LunationKind, ScanOptions as LunationScanOptions,
    scan_lunations,
};
use crate::ops::compute_gst;
use crate::ops::{
    Ayanamsa, Chart, ChartOptions, HouseSystem, ZodiacCalculation, compute_chart_from_birth,
};
use crate::{BirthData, BirthTime};

pub fn format_in_location(ndt: NaiveDateTime, loc: &Option<Location>) -> String {
    let utc_dt = DateTime::<Utc>::from_naive_utc_and_offset(ndt, Utc);

    if let Some(l) = loc {
        if let Ok(tz) = l.timezone.parse::<Tz>() {
            let local = utc_dt.with_timezone(&tz);
            return format!(
                "{} {}",
                local.format("%Y-%m-%d %H:%M:%S"),
                local.format("%Z")
            );
        }
    }

    format!("{} UTC", utc_dt.format("%Y-%m-%d %H:%M:%S"))
}

fn prompt(msg: &str) -> String {
    print!("{msg} ");
    io::stdout().flush().unwrap();
    let mut s = String::new();
    io::stdin().read_line(&mut s).unwrap();
    s.trim().to_string()
}

fn parse_one_based_index(raw: &str, len: usize) -> Option<usize> {
    raw.trim()
        .parse::<usize>()
        .ok()?
        .checked_sub(1)
        .filter(|&i| i < len)
}

fn prompt_list_index(len: usize) -> Option<usize> {
    let sel = prompt("> ");
    if sel.eq_ignore_ascii_case("q") {
        return None;
    }
    let idx = parse_one_based_index(&sel, len);
    if idx.is_none() {
        println!("Invalid selection.");
    }
    idx
}

fn prompt_chart_options() -> ChartOptions {
    println!("\n--- CHART OPTIONS ---");
    println!("Select house system [default: Whole Sign]:");
    for (i, hs) in HouseSystem::all().iter().enumerate() {
        println!("{:2}) {}", i + 1, hs.label());
    }
    let hs_raw = prompt("> ");
    let house_systems = HouseSystem::all();
    let house_system = parse_one_based_index(&hs_raw, house_systems.len())
        .map(|i| house_systems[i])
        .unwrap_or_else(HouseSystem::default);

    println!("\nSelect zodiac type:");
    println!("1) Tropical (default)");
    println!("2) Sidereal");
    let zodiac_raw = prompt("> ");

    let zodiac = if zodiac_raw.trim() == "2" {
        println!("\nSelect ayanāṁśa [default: Lahiri]:");
        for (i, ay) in Ayanamsa::all().iter().enumerate() {
            println!("{:2}) {}", i + 1, ay.label());
        }
        let ay_raw = prompt("> ");
        let ayanamsas = Ayanamsa::all();
        let ayanamsa = parse_one_based_index(&ay_raw, ayanamsas.len())
            .map(|i| ayanamsas[i])
            .unwrap_or(Ayanamsa::Lahiri);
        ZodiacCalculation::Sidereal { ayanamsa }
    } else {
        ZodiacCalculation::Tropical
    };

    ChartOptions {
        house_system,
        zodiac,
    }
}

fn slugify_case_label(label: &str) -> String {
    let mut slug = label
        .trim()
        .to_ascii_lowercase()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '_' })
        .collect::<String>();

    while slug.contains("__") {
        slug = slug.replace("__", "_");
    }

    slug.trim_matches('_').to_string()
}

/// Open a Charming-generated HTML file in the system's default HTML viewer.
/// No-op for non-HTML paths so callers can pass any export target safely.
pub fn open_html_in_default_viewer(path: &Path) {
    if !is_html_file(path) {
        return;
    }

    if !path.exists() {
        eprintln!("HTML output not found at {}", path.display());
        return;
    }

    let target = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    let target_str = target.to_string_lossy();
    match open_in_os_viewer(&target_str) {
        Ok(()) => println!("Opened {} in the default HTML viewer.", target.display()),
        Err(e) => eprintln!(
            "Saved HTML to {} but could not open it automatically: {}",
            target.display(),
            e
        ),
    }
}

fn is_html_file(path: &Path) -> bool {
    path.extension()
        .and_then(|ext| ext.to_str())
        .map(|ext| matches!(ext.to_ascii_lowercase().as_str(), "html" | "htm"))
        .unwrap_or(false)
}

pub(crate) fn open_in_os_viewer(target: &str) -> Result<(), String> {
    let status = if cfg!(target_os = "windows") {
        Command::new("cmd").args(["/c", "start", "", target]).status()
    } else if cfg!(target_os = "macos") {
        Command::new("open").arg(target).status()
    } else {
        Command::new("xdg-open").arg(target).status()
    };
    match status {
        Ok(st) if st.success() => Ok(()),
        Ok(st) => Err(format!("viewer command exited with status {st} for '{target}'")),
        Err(e) => Err(format!("Failed launching system viewer for '{target}': {e}")),
    }
}

const HEADER_EMOJI_FONT_NAME: &str = "MononokiNerdFont-Regular.ttf";

pub fn run_cli() {
    show_banner();
    loop {
        match show_main_menu().as_str() {
            "1" => handle_create_case(),
            "2" => handle_list_cases(),
            "3" => handle_investigative_vault_menu(),
            "4" => handle_year_ephemeris_menu(None),
            "5" => handle_planetarium_snapshot_menu(None, None, None),
            "6" => handle_system_and_support_menu(),
            "q" | "Q" => {
                println!("Deactivated.");
                break;
            }
            _ => println!("Invalid selection."),
        }
    }
}

fn show_banner() {
    if crate::screen_reader::active() {
        // The ASCII-art logo is noise read aloud.
        println!("PARABOLA. Screen reader mode is on. Type the number of a choice, then Return.");
        return;
    }
    stage_banner_font();
    let banner = include_str!("../assets/banner.txt");
    let colorize = std::env::var_os("NO_COLOR").is_none() && std::io::IsTerminal::is_terminal(&io::stdout());
    if !colorize {
        print!("{banner}");
        return;
    }
    const STOPS: [[u8; 3]; 5] = [
        [0, 32, 76],
        [49, 68, 107],
        [123, 123, 120],
        [188, 175, 111],
        [255, 233, 69],
    ];
    let lines: Vec<&str> = banner.lines().collect();
    let max_cols = lines.iter().map(|l| l.chars().count()).max().unwrap_or(1).max(1);
    let mut out = io::BufWriter::new(io::stdout().lock());
    for (row, line) in lines.iter().enumerate() {
        for (col, ch) in line.chars().enumerate() {
            let t = ((col as f32 / max_cols as f32) * 0.75 + (row as f32 / lines.len().max(1) as f32) * 0.25).clamp(0.0, 1.0);
            let scaled = t * (STOPS.len() - 1) as f32;
            let idx = (scaled.floor() as usize).min(STOPS.len() - 2);
            let f = scaled - idx as f32;
            let [r0, g0, b0] = STOPS[idx];
            let [r1, g1, b1] = STOPS[idx + 1];
            let r = (r0 as f32 + (r1 as f32 - r0 as f32) * f).round() as u8;
            let g = (g0 as f32 + (g1 as f32 - g0 as f32) * f).round() as u8;
            let b = (b0 as f32 + (b1 as f32 - b0 as f32) * f).round() as u8;
            let _ = write!(out, "\x1b[38;2;{r};{g};{b}m{ch}");
        }
        let _ = writeln!(out, "\x1b[0m");
    }
}

fn stage_banner_font() {
    let source = std::path::Path::new("fonts").join(HEADER_EMOJI_FONT_NAME);
    if !source.is_file() {
        return;
    }
    if let Some(mut dir) = crate::codec::user_data_local_dir() {
        dir.push("parabola");
        dir.push("fonts");
        if fs::create_dir_all(&dir).is_err() {
            return;
        }
        let font_path = dir.join(HEADER_EMOJI_FONT_NAME);
        if font_path.exists() {
            return;
        }
        if fs::copy(&source, &font_path).is_ok() {
            println!("Staged banner emoji font at {}", font_path.display());
        }
    }
}
fn show_main_menu() -> String {
    println!("\n=== PARABOLA CLI ===");
    println!("1) Create Case (Legacy Prompt)");
    println!("2) List Legacy Vault Files");
    println!("3) Investigative Case Vault (Multi-Chart / Notes / Compare / ZR)");
    println!("4) Year Ephemeris Breakdown (Month-by-Month)");
    println!("5) Planetarium Sky & Heliocentric Snapshot");
    println!("6) System Status & Voluntary Support Links");
    println!("Q) Quit");
    prompt("> ")
}

fn handle_system_and_support_menu() {
    println!("\n=== SYSTEM STATUS & SUPPORT LINKS ===");
    if let crate::intent::CommandResult::EphemerisStatus { status } =
        crate::intent::execute_command_core(&crate::intent::Command::GetEphemerisStatus)
    {
        println!(
            "Ephemeris: {} ({}..{}, {:.2} MiB, {} entries, {})",
            status.profile,
            status.start_year,
            status.end_year,
            status.size_mib,
            status.entry_count,
            status.ephemeris_source
        );
    }
    let donate_url = crate::support::default_donate_url();
    if let crate::intent::CommandResult::SupportLinks { links } =
        crate::intent::execute_command_core(&crate::intent::Command::GetSupportLinks)
    {
        loop {
            println!("License:        Apache-2.0 (Clean-Room Experimental Build)");
            println!("Primary Donate: {donate_url}");
            println!("Support & Social:");
            for link in &links {
                match &link.url {
                    Some(u) => println!("  - {:16} {} ({u})", link.label, link.handle),
                    None => println!("  - {:16} [COMING SOON]", link.label),
                }
            }
            println!("\n  P) Patreon | K) Ko-fi | S) Strike | C) Cash App | X) X (@deptoftheunseen) | Enter) Back");
            let choice = prompt("> ").trim().to_ascii_lowercase();
            match choice.as_str() {
                "d" => {
                    println!("Support PARABOLA -> {donate_url}");
                    let _ = open_external_url_in_browser(&donate_url);
                }
                "p" | "k" | "s" | "c" | "x" => {
                    let target_id = match choice.as_str() {
                        "p" => "patreon",
                        "k" => "kofi",
                        "s" => "strike",
                        "c" => "cashapp",
                        _ => "x_social",
                    };
                    if let Some(url) = links
                        .iter()
                        .find(|l| l.id == target_id)
                        .and_then(|l| l.url.as_deref())
                    {
                        println!("Opening {url} ...");
                        let _ = open_external_url_in_browser(url);
                    }
                }
                _ => break,
            }
        }
    }
}

fn open_external_url_in_browser(url: &str) -> Result<(), String> {
    let trimmed = url.trim();
    if !trimmed.starts_with("https://") && !trimmed.starts_with("http://") {
        return Err("Unsupported URL scheme".to_string());
    }
    open_in_os_viewer(trimmed)
}

fn handle_create_case() {
    match prompt_birth_data() {
        Some((bd, location)) => {
            let chart_options = prompt_chart_options();
            let ctx = crate::runtime::ExecCtx::root(crate::runtime::OperationType::Other("CLI compute"));
            match compute_chart_from_birth(&bd, location.as_ref(), &chart_options, &ctx) {
                RecoveryResult::Success((chart, soa))
                | RecoveryResult::Recovered {
                    data: (chart, soa), ..
                } => {
                    println!("\nCase Created: {:?}", bd.name);
                    handle_case_menu(&bd, &location, &chart, &soa);
                }
                RecoveryResult::Fatal(e) => eprintln!("Error computing chart: {}", e.message),
                _ => eprintln!("Unexpected result from chart computation"),
            }
        }
        None => println!("Cancelled."),
    }
}

fn handle_case_menu(
    bd: &BirthData,
    loc: &Option<Location>,
    chart: &Chart,
    soa: &crate::soa::ChartSoA,
) {
    loop {
        println!(
            "\n--- CASE MENU: {:?} ---",
            bd.name.as_deref().unwrap_or("Untitled")
        );
        println!("1) View Chart");
        println!("2) Zodiacal Releasing");
        println!("3) Astrocartography");
        println!("4) Save Case");
        println!("5) Lunations");
        println!("6) Planetarium Sky & Heliocentric View");
        println!("B) Back to Main Menu");

        match prompt("> ").to_uppercase().as_str() {
            "1" => display_chart(bd, loc, chart, soa),
            "2" => handle_zr_menu(bd, soa),
            "3" => handle_acg_menu(bd, soa),
            "4" => chart_save_menu(bd, loc, chart, soa),
            "5" => display_lunations_for_chart(chart),
            "6" => handle_planetarium_snapshot_menu(
                Some(chart.jd_ut),
                loc.as_ref().map(|l| l.latitude),
                loc.as_ref().map(|l| l.longitude),
            ),
            "B" => break,
            _ => println!("Invalid selection."),
        }
    }
}

fn display_chart(
    bd: &BirthData,
    location: &Option<Location>,
    chart: &Chart,
    soa: &crate::soa::ChartSoA,
) {
    println!("\n--- BIRTH DATA ---");
    println!("Name: {:?}", bd.name);
    if let Some(p) = &bd.pronouns {
        println!("Pronouns: {}", p);
    }
    println!("Date: {}", bd.date);
    match bd.time {
        BirthTime::Known {
            hour,
            minute,
            second,
        } => println!("Time: {:02}:{:02}:{:02}", hour, minute, second),
        _ => println!("Time: {:?}", bd.time),
    }
    if let Some(l) = location {
        println!("Location: {}", l.name);
    }
    println!("House System: {}", chart.options.house_system.label());
    println!("Zodiac: {}", chart.options.zodiac.label());

    println!("\n--- PLANETS ---");
    for p in &soa.planets {
        println!(
            "{:<10} {:>8.4}°  {:?} {:02}°{:02}'{:02}\"  (dist={:.4})",
            p.name,
            p.lon,
            p.position.sign,
            p.position.degrees,
            p.position.minutes,
            p.position.seconds,
            p.dist
        );
    }

    if let Some(houses) = &soa.houses {
        println!("\n--- HOUSES ---");
        for (i, cusp) in houses.iter().enumerate() {
            println!("House {:2}: {:>8.4}°", i + 1, cusp);
        }
    }

    println!("\n--- LOTS ---");
    if soa.lots.is_empty() {
        println!("(No lots calculated - requires known time/Ascendant)");
    } else {
        for lot in &soa.lots {
            println!(
                "{:<10} {:>8.4}°  {:?} {:02}°{:02}'{:02}\"",
                lot.name,
                lot.lon,
                lot.position.sign,
                lot.position.degrees,
                lot.position.minutes,
                lot.position.seconds
            );
        }
    }

    println!("\n--- MIDPOINTS ---");
    if soa.midpoints.is_empty() {
        println!("(No midpoints calculated)");
    } else {
        for mp in &soa.midpoints {
            println!(
                "{:<20} {:>8.4}°  {:?} {:02}°{:02}'{:02}\"",
                mp.name,
                mp.lon,
                mp.position.sign,
                mp.position.degrees,
                mp.position.minutes,
                mp.position.seconds
            );
        }
    }

    println!("\n(Press Enter to return, or 'E' to export)");
    let choice = prompt("");
    if choice.eq_ignore_ascii_case("e") {
        handle_chart_export(bd, location, soa);
    }
}

fn display_lunations_for_chart(chart: &Chart) {
    display_lunations_for_jd(chart.jd_ut, &chart.options);
}

fn display_lunations_for_jd(jd: f64, options: &ChartOptions) {
    let window_raw = prompt("Lunation window in days [default: 60]:");
    let window: f64 = if window_raw.trim().is_empty() {
        60.0
    } else {
        window_raw.parse().unwrap_or(60.0)
    };

    let eph = LunationConfig {
        zodiac: options.zodiac,
        sidereal_config: None,
    };
    let lunations = scan_lunations(
        jd - window,
        jd + window,
        &eph,
        LunationScanOptions::default(),
    );

    if lunations.is_empty() {
        println!("No lunations found in the window.");
        return;
    }

    println!("\n--- Lunations (±{} days) ---", window);
    for (i, l) in lunations.iter().enumerate() {
        let dt = crate::ops::jd_to_utc(l.jd);
        let sign = Sign::from_index(l.sign as usize);
        let deg_in_sign = l.ecliptic_longitude % 30.0;
        let kind = match l.kind {
            LunationKind::New => "New",
            LunationKind::Full => "Full",
            LunationKind::SolarEclipse => "Solar Eclipse",
            LunationKind::LunarEclipse => "Lunar Eclipse",
        };
        let eclipse_tag = if l.is_eclipse { " (Eclipse)" } else { "" };
        println!(
            "{:2}) {}  {} UTC  {:>6.2}° {:?}  node_orb={:.2}°{}",
            i + 1,
            kind,
            dt.format("%Y-%m-%d %H:%M"),
            deg_in_sign,
            sign,
            l.node_orb,
            eclipse_tag
        );
    }
}

fn handle_zr_menu(bd: &BirthData, soa: &crate::soa::ChartSoA) {
    if soa.lots.is_empty() {
        println!("Cannot run ZR: No lots available (requires known birth time).");
        return;
    }

    println!("\n--- ZODIACAL RELEASING ---");
    println!("Select a Lot to release from:");
    for (i, lot) in soa.lots.iter().enumerate() {
        println!("{}) {} ({:?})", i + 1, lot.name, lot.position.sign);
    }
    println!("Q) Cancel");

    let Some(idx) = prompt_list_index(soa.lots.len()) else {
        return;
    };

    let lot = &soa.lots[idx];
    println!(
        "\nReleasing from Lot of {} ({:?})",
        lot.name, lot.position.sign
    );

    let date_raw = prompt("Start date (YYYY-MM-DD or MM-DD-YYYY) [default: birth date (UT)]:");
    let start_date = if date_raw.trim().is_empty() {
        crate::ops::jd_to_utc(soa.jd_ut)
    } else {
        crate::input::parse_date(&date_raw)
            .expect("Invalid date")
            .and_hms_opt(0, 0, 0)
            .unwrap()
    };

    let span_raw = prompt("Span in years [default: 100]:");
    let span = if span_raw.trim().is_empty() {
        100.0
    } else {
        span_raw.parse().unwrap_or(100.0)
    };

    let zr_result = compute_zr(start_date, lot.position.sign, span);

    handle_zr_view(bd, &zr_result);
}
fn handle_zr_view(bd: &BirthData, zr: &crate::zr::ZRResult) {
    view_periods(bd, zr.l1.clone(), 1, None, zr);
}

fn view_periods(
    bd: &BirthData,
    periods: Vec<crate::zr::ZRPeriod>,
    level: u8,
    parent_period: Option<&crate::zr::ZRPeriod>,
    full_zr: &crate::zr::ZRResult,
) {
    loop {
        if let Some(p) = parent_period {
            let start_str = format_in_location(p.start, &bd.location);
            println!(
                "\n--- L{} Subperiods for L{}: {:?} ({}) ---",
                level,
                level - 1,
                p.sign,
                start_str
            );
        } else {
            println!("\n--- L1 PERIODS ---");
        }

        if periods.is_empty() {
            println!("(No periods found)");
        }
        for (i, p) in periods.iter().enumerate() {
            let start_local = format_in_location(p.start, &bd.location);
            let end_local = format_in_location(p.end, &bd.location);

            let lob_mark = if p.is_lob { " (LoB)" } else { "" };

            println!(
                "{:3}) {:<11} {} -> {}{}",
                i + 1,
                format!("{:?}", p.sign),
                start_local,
                end_local,
                lob_mark
            );
        }

        println!("\nEnter number to view subperiods, 'e' to export, or 'b' to go back.");

        let choice = prompt("> ");
        if choice.eq_ignore_ascii_case("b") {
            break;
        }
        if choice.eq_ignore_ascii_case("e") {
            handle_zr_export(bd, full_zr);
            continue;
        }

        if let Ok(local_idx) = choice.parse::<usize>() {
            if local_idx >= 1 && local_idx <= periods.len() {
                let selected_period = &periods[local_idx - 1];

                if level < 8 {
                    let subperiods = crate::zr::compute_subperiods(
                        std::slice::from_ref(selected_period),
                        level + 1,
                    );
                    view_periods(bd, subperiods, level + 1, Some(selected_period), full_zr);
                } else {
                    println!("Max level (8) reached.");
                }
            } else {
                println!("Invalid index.");
            }
        }
    }
}

fn prompt_birth_data() -> Option<(BirthData, Option<Location>)> {
    println!("\n--- ENTER BIRTH / EVENT DATA ---");

    let name_raw = prompt("Name/label (optional, enter to skip):");
    let name = if name_raw.is_empty() {
        None
    } else {
        Some(name_raw)
    };

    let pronouns_raw = prompt("Pronouns (optional, enter to skip):");
    let pronouns = if pronouns_raw.is_empty() {
        None
    } else {
        Some(pronouns_raw)
    };

    let date_raw = prompt("Date (YYYY-MM-DD, or 'q' to cancel):");
    if date_raw.eq_ignore_ascii_case("q") {
        return None;
    }

    let date = crate::input::parse_date(&date_raw).expect("Invalid date format");

    let time_raw = prompt("Time (HH:MM[:SS], sunrise, noon, unknown):");
    let time = crate::input::parse_time(&time_raw).unwrap_or_else(|e| panic!("{}", e));

    let loc_raw = prompt("Location (city, city/state, city/country; blank = unknown):");

    let location = if loc_raw.is_empty() {
        None
    } else {
        match location::find_city(&loc_raw) {
            Some(loc) => {
                println!(
                    "Resolved: {} ({}, {}), lat={}, lon={}",
                    loc.name, loc.admin1_code, loc.country_code, loc.latitude, loc.longitude
                );
                Some(loc)
            }
            None => {
                println!("Warning: could not resolve location.");
                None
            }
        }
    };

    Some((
        BirthData {
            name,
            date,
            time,
            location: location.clone(),
            pronouns,
        },
        location,
    ))
}

#[derive(Debug, Serialize, Deserialize, Clone)]
struct StoredPlanet {
    name: String,
    ipl: i32,
    lon: f64,
    lat: f64,
    distance: f64,
    #[serde(default)]
    sign: String,
    #[serde(default)]
    position_dms: String,
}

#[derive(Debug, Serialize, Deserialize, Clone)]
struct StoredLot {
    name: String,
    lon: f64,
    sign: Sign,
}

#[derive(Debug, Serialize, Deserialize, Clone)]
struct StoredChart {
    created_utc: String,
    label: Option<String>,
    pronouns: Option<String>,
    name_only: bool,
    jd_ut: f64,
    date: String,
    time_desc: String,
    location_name: Option<String>,
    location_lat: Option<f64>,
    location_lon: Option<f64>,
    #[serde(default)]
    location_tz: Option<String>,
    planets: Vec<StoredPlanet>,
    houses: Option<Vec<f64>>,
    #[serde(default)]
    lots: Option<Vec<StoredLot>>,
    #[serde(default)]
    midpoints: Option<Vec<StoredLot>>,
    #[serde(default)]
    options: ChartOptions,
}

#[derive(Debug, Serialize, Deserialize, Clone)]
struct CaseFile {
    id: String,
    label: String,
    charts: Vec<StoredChart>,
}

fn vault_root() -> PathBuf {
    let home = std::env::var("HOME").unwrap_or_else(|_| ".".to_string());
    PathBuf::from(home).join(".parabola_vault")
}

fn cases_dir() -> PathBuf {
    vault_root().join("cases")
}

fn ensure_dirs() -> io::Result<()> {
    fs::create_dir_all(cases_dir())
}

fn next_case_id(label: &str) -> String {
    let base = {
        let s = slugify_case_label(label);
        if s.is_empty() {
            "untitled_case".to_string()
        } else {
            s
        }
    };

    let mut candidate = base.clone();
    let mut counter = 1;
    loop {
        let path = cases_dir().join(format!("{}.toml", candidate));
        if !path.exists() {
            return candidate;
        }
        counter += 1;
        candidate = format!("{}-{}", base, counter);
    }
}

fn chart_save_menu(
    bd: &BirthData,
    loc: &Option<Location>,
    chart: &Chart,
    soa: &crate::soa::ChartSoA,
) {
    println!("\nWhat would you like to do with this chart?");
    println!("1) Save as a new case");
    println!("2) Attach to an existing case");
    println!("Enter) Skip saving");

    let choice = prompt("> ");
    match choice.as_str() {
        "1" => {
            if let Err(e) = save_chart_new_case(bd, loc, chart, soa) {
                eprintln!("Failed to save new case: {}", e);
            }
        }
        "2" => {
            if let Err(e) = save_chart_existing_case(bd, loc, chart, soa) {
                eprintln!("Failed to attach to existing case: {}", e);
            }
        }
        _ => {
            println!("Not saving chart.");
        }
    }
}

fn save_chart_new_case(
    bd: &BirthData,
    loc: &Option<Location>,
    chart: &Chart,
    soa: &crate::soa::ChartSoA,
) -> io::Result<()> {
    ensure_dirs()?;

    let label = prompt("Case label (e.g., person's name or situation):");
    let label = if label.trim().is_empty() {
        "Untitled Case".to_string()
    } else {
        label.trim().to_string()
    };

    let id = next_case_id(&label);

    let stored_chart = make_stored_chart(bd, loc, chart, soa);

    let case = CaseFile {
        id: id.clone(),
        label: label.clone(),
        charts: vec![stored_chart],
    };

    let case_path = cases_dir().join(format!("{}.toml", id));
    let toml_str = toml::to_string_pretty(&case).expect("serializing case failed");
    fs::write(&case_path, toml_str)?;

    println!("Saved chart as new case '{}' (id={})", label, id);
    Ok(())
}

fn save_chart_existing_case(
    bd: &BirthData,
    loc: &Option<Location>,
    chart: &Chart,
    soa: &crate::soa::ChartSoA,
) -> io::Result<()> {
    ensure_dirs()?;

    let cases = load_all_cases()?;
    if cases.is_empty() {
        println!("No existing cases. Create a new one instead.");
        return Ok(());
    }

    println!("\nExisting cases:");
    for (idx, (path, c)) in cases.iter().enumerate() {
        println!("{:2}) [{}] {}", idx + 1, c.id, c.label);
        if !c.charts.is_empty() {
            println!("    ({} chart(s))", c.charts.len());
        }
        println!("    File: {}", path.display());
    }

    let sel_raw = prompt("Select case number to attach to (or 'q' to cancel):");
    if sel_raw.eq_ignore_ascii_case("q") {
        println!("Cancelled.");
        return Ok(());
    }
    let Some(idx) = parse_one_based_index(&sel_raw, cases.len()) else {
        println!("Invalid selection.");
        return Ok(());
    };

    let (path, mut case) = cases[idx].clone();
    let stored_chart = make_stored_chart(bd, loc, chart, soa);
    case.charts.push(stored_chart);

    let toml_str = toml::to_string_pretty(&case).expect("serializing case failed");
    fs::write(&path, toml_str)?;

    println!("Attached chart to case '{}' (id={})", case.label, case.id);
    Ok(())
}

fn make_stored_chart(
    bd: &BirthData,
    loc: &Option<Location>,
    chart: &Chart,
    soa: &crate::soa::ChartSoA,
) -> StoredChart {
    let created_utc = Utc::now().to_rfc3339();

    let time_desc = match bd.time {
        BirthTime::Known {
            hour,
            minute,
            second,
        } => format!("{:02}:{:02}:{:02}", hour, minute, second),
        BirthTime::Sunrise => "Sunrise".to_string(),
        BirthTime::Noon => "Noon".to_string(),
        BirthTime::Unknown => "Unknown".to_string(),
    };

    let (loc_name, loc_lat, loc_lon, loc_tz) = if let Some(l) = loc {
        (
            Some(l.name.clone()),
            Some(l.latitude),
            Some(l.longitude),
            Some(l.timezone.clone()),
        )
    } else {
        (None, None, None, None)
    };

    let planets = chart
        .planets
        .iter()
        .map(|p| {
            let pos = crate::zodiac::ZodiacPosition::from_lon(p.lon);
            StoredPlanet {
                name: p.name.to_string(),
                ipl: p.ipl,
                lon: p.lon,
                lat: p.lat,
                distance: p.distance,
                sign: format!("{:?}", pos.sign),
                position_dms: format!("{:02}°{:02}'", pos.degrees, pos.minutes),
            }
        })
        .collect();

    let houses_vec = chart.houses.map(|h| h[1..=12].to_vec());

    let (pronouns, name_only) = match &bd.pronouns {
        Some(p) => (Some(p.clone()), false),
        None => (None, true),
    };

    let lots = if !soa.lots.is_empty() {
        Some(
            soa.lots
                .iter()
                .map(|l| StoredLot {
                    name: l.name.clone(),
                    lon: l.lon,
                    sign: l.position.sign,
                })
                .collect(),
        )
    } else {
        None
    };

    let midpoints = if !soa.midpoints.is_empty() {
        Some(
            soa.midpoints
                .iter()
                .map(|m| StoredLot {
                    name: m.name.clone(),
                    lon: m.lon,
                    sign: m.position.sign,
                })
                .collect(),
        )
    } else {
        None
    };

    StoredChart {
        created_utc,
        label: bd.name.clone(),
        pronouns,
        name_only,
        jd_ut: chart.jd_ut,
        date: bd.date.to_string(),
        time_desc,
        location_name: loc_name,
        location_lat: loc_lat,
        location_lon: loc_lon,
        location_tz: loc_tz,
        planets,
        houses: houses_vec,
        lots,
        midpoints,
        options: chart.options.clone(),
    }
}

fn load_all_cases() -> io::Result<Vec<(PathBuf, CaseFile)>> {
    let mut out = Vec::new();
    let dir = cases_dir();
    if !dir.exists() {
        return Ok(out);
    }

    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let path = entry.path();
        if path.extension().and_then(|s| s.to_str()) != Some("toml") {
            continue;
        }

        match fs::read_to_string(&path) {
            Ok(contents) => match toml::from_str::<CaseFile>(&contents) {
                Ok(case) => out.push((path.clone(), case)),
                Err(e) => {
                    eprintln!("Skipping invalid case file {}: {}", path.display(), e);
                }
            },
            Err(e) => {
                eprintln!("Failed to read {}: {}", path.display(), e);
            }
        }
    }

    Ok(out)
}

fn handle_list_cases() {
    match load_all_cases() {
        Ok(cases) => {
            if cases.is_empty() {
                println!("\nNo cases found.");
                return;
            }

            println!("\n=== Existing Cases ===");
            for (idx, (_, case)) in cases.iter().enumerate() {
                println!("{:2}) [{}] {}", idx + 1, case.id, case.label);
            }

            println!("Q) Back");
            let Some(idx) = prompt_list_index(cases.len()) else {
                return;
            };

            let (path, case) = &cases[idx];
            handle_existing_case_menu(path.clone(), case.clone());
        }
        Err(e) => eprintln!("Error loading cases: {}", e),
    }
}

fn select_case_chart(case: &CaseFile) -> Option<(usize, &StoredChart)> {
    if case.charts.is_empty() {
        println!("This case has no charts.");
        return None;
    }
    println!("\nSelect a chart:");
    for (i, ch) in case.charts.iter().enumerate() {
        println!("{:2}) {} ({})", i + 1, ch.label.as_deref().unwrap_or("Unnamed"), ch.date);
    }
    println!("Q) Cancel");
    let idx = prompt_list_index(case.charts.len())?;
    Some((idx, &case.charts[idx]))
}

fn reconstruct_stored_chart(stored: &StoredChart) -> Option<(BirthData, crate::soa::ChartSoA)> {
    let time = crate::input::parse_time(&stored.time_desc).unwrap_or(BirthTime::Unknown);
    let location = if let (Some(name), Some(lat), Some(lon)) = (
        &stored.location_name,
        stored.location_lat,
        stored.location_lon,
    ) {
        let tz = stored
            .location_tz
            .clone()
            .or_else(|| location::find_city(name).map(|f| f.timezone))
            .unwrap_or_else(|| "UTC".to_string());
        Some(Location {
            geonameid: 0,
            name: name.clone(),
            asciiname: name.clone(),
            alternatenames: Vec::new(),
            latitude: lat,
            longitude: lon,
            feature_class: String::new(),
            feature_code: String::new(),
            country_code: String::new(),
            cc2: String::new(),
            admin1_code: String::new(),
            admin2_code: String::new(),
            admin3_code: String::new(),
            admin4_code: String::new(),
            population: 0,
            elevation: None,
            dem: None,
            timezone: tz,
            modification_date: String::new(),
        })
    } else {
        None
    };

    let bd = BirthData {
        name: stored.label.clone(),
        date: NaiveDate::parse_from_str(&stored.date, "%Y-%m-%d").unwrap(),
        time,
        location: location.clone(),
        pronouns: None,
    };

    let ctx = crate::runtime::ExecCtx::root(crate::runtime::OperationType::Other("CLI compute"));
    let (_chart, soa) = match compute_chart_from_birth(&bd, location.as_ref(), &stored.options, &ctx)
    {
        RecoveryResult::Success(v) => v,
        RecoveryResult::Recovered { data, .. } => data,
        _ => {
            println!("Failed to reconstruct chart.");
            return None;
        }
    };
    Some((bd, soa))
}

fn handle_existing_case_menu(path: PathBuf, case: CaseFile) {
    loop {
        println!("\n--- CASE: {} [{}] ---", case.label, case.id);
        println!("1) View Charts");
        println!("2) Run Zodiacal Releasing");
        println!("3) Astrocartography");
        println!("4) Lunations");
        println!("B) Back");

        match prompt("> ").to_uppercase().as_str() {
            "1" => show_case_charts(&case),
            "2" => run_zr_on_case(&path, &case),
            "3" => run_acg_on_case(&path, &case),
            "4" => run_lunations_on_case(&path, &case),
            "B" => break,
            _ => println!("Invalid selection."),
        }
    }
}
fn show_case_charts(case: &CaseFile) {
    if case.charts.is_empty() {
        println!("\nNo charts in this case.");
        return;
    }

    println!("\n--- Charts in Case '{}' ---", case.label);
    for (i, ch) in case.charts.iter().enumerate() {
        println!(
            "{:2}) {}  ({})",
            i + 1,
            ch.label.as_deref().unwrap_or("Untitled"),
            ch.date
        );
    }
    println!("\nEnter number to view chart file content, or Enter to go back.");
    let sel = prompt("> ");
    if sel.trim().is_empty() {
        return;
    }

    if let Ok(idx) = sel.parse::<usize>() {
        if idx >= 1 && idx <= case.charts.len() {
            let ch = &case.charts[idx - 1];
            println!("\n--- Chart File Content ---");
            match toml::to_string_pretty(ch) {
                Ok(s) => println!("{}", s),
                Err(e) => println!("Error serializing chart: {}", e),
            }
            println!("\n(Press Enter)");
            let _ = prompt("");
        } else {
            println!("Invalid selection.");
        }
    }
}
fn run_zr_on_case(path: &PathBuf, case: &CaseFile) {
    let Some((idx, stored)) = select_case_chart(case) else {
        return;
    };
    let start_dt = crate::ops::jd_to_utc(stored.jd_ut);
    let Some((fake_bd, soa)) = reconstruct_stored_chart(stored) else {
        return;
    };

    if soa.lots.is_empty() {
        println!("Chart has no lots. Attempting to recompute...");
    }

    if !soa.lots.is_empty() {
        let needs_update = stored.lots.is_none() || stored.lots.as_ref().unwrap().is_empty();

        if needs_update {
            println!("Recovered Lots. Updating case file...");
            let mut new_case = case.clone();
            let mut new_stored = stored.clone();

            new_stored.lots = Some(
                soa.lots
                    .iter()
                    .map(|l| StoredLot {
                        name: l.name.clone(),
                        lon: l.lon,
                        sign: l.position.sign,
                    })
                    .collect(),
            );

            new_case.charts[idx] = new_stored;

            match toml::to_string_pretty(&new_case) {
                Ok(s) => {
                    if let Err(e) = fs::write(path, s) {
                        eprintln!("Failed to write updated case file: {}", e);
                    } else {
                        println!("Case file updated with Lots.");
                    }
                }
                Err(e) => eprintln!("Failed to serialize updated case: {}", e),
            }
        }
    }

    if soa.lots.is_empty() {
        println!("Could not recover Lots (requires known birth time/Ascendant).");
        return;
    }

    println!("\nSelect a Lot:");
    for (i, lot) in soa.lots.iter().enumerate() {
        println!("{:2}) {} ({:?})", i + 1, lot.name, lot.position.sign);
    }
    println!("Q) Cancel");

    let Some(lot_idx) = prompt_list_index(soa.lots.len()) else {
        return;
    };

    let lot = &soa.lots[lot_idx];

    let span_raw = prompt("Span in years [default: 120]:");
    let span = if span_raw.trim().is_empty() {
        120.0
    } else {
        span_raw.parse().unwrap_or(120.0)
    };

    let zr = compute_zr(start_dt, lot.position.sign, span);

    handle_zr_view(&fake_bd, &zr);
}

fn run_lunations_on_case(_path: &PathBuf, case: &CaseFile) {
    let Some((_, stored)) = select_case_chart(case) else {
        return;
    };
    let options = stored.options.clone();
    display_lunations_for_jd(stored.jd_ut, &options);
}

fn prompt_export_format(heading: &str, inline_prompt: bool) -> Option<ExportFormat> {
    println!("\n--- {heading} ---");
    if inline_prompt {
        println!("1) Text (.txt)  2) CSV (.csv)  3) JSON (.json)  4) Markdown (.md)  Q) Cancel");
    } else {
        println!("Select format:");
        println!("1) Text (.txt)");
        println!("2) CSV (.csv)");
        println!("3) JSON (.json)");
        println!("4) Markdown (.md)");
        println!("Q) Cancel");
    }
    let choice = prompt("> ");
    match choice.trim().to_lowercase().as_str() {
        "1" | "txt" => Some(ExportFormat::Txt),
        "2" | "csv" => Some(ExportFormat::Csv),
        "3" | "json" => Some(ExportFormat::Json),
        "4" | "md" | "markdown" => Some(ExportFormat::Markdown),
        "q" => None,
        _ => {
            println!("Invalid selection.");
            None
        }
    }
}

fn prompt_export_path(bd: &BirthData, suffix: &str, format: ExportFormat) -> PathBuf {
    let base = bd
        .name
        .as_deref()
        .unwrap_or("untitled")
        .replace(' ', "_")
        .to_lowercase();
    let default_name = format!("{base}_{suffix}.{}", format.extension());
    let filename = prompt(&format!("Filename [default: {}]:", default_name));
    PathBuf::from(if filename.trim().is_empty() {
        default_name
    } else {
        filename
    })
}

fn finish_export<E: std::fmt::Display>(res: Result<(), E>, path: &Path, ok_label: &str, open_html: bool) {
    match res {
        Ok(_) => {
            println!("{ok_label} {}", path.display());
            if open_html {
                open_html_in_default_viewer(path);
            }
        }
        Err(e) => eprintln!("Export failed: {}", e),
    }
}

fn handle_chart_export(bd: &BirthData, loc: &Option<Location>, soa: &crate::soa::ChartSoA) {
    let Some(format) = prompt_export_format("EXPORT CHART", false) else {
        return;
    };
    let path = prompt_export_path(bd, "chart", format);
    finish_export(
        export::export_chart(bd, loc, soa, format, path.clone()),
        &path,
        "Exported to",
        true,
    );
}

fn handle_zr_export(bd: &BirthData, zr: &crate::zr::ZRResult) {
    let Some(format) = prompt_export_format("EXPORT ZODIACAL RELEASING", false) else {
        return;
    };
    let levels_raw = prompt("Max depth level (1-8) [default: 4]:");
    let max_level = if levels_raw.trim().is_empty() {
        4
    } else {
        levels_raw.parse().unwrap_or(4)
    }
    .clamp(1, 8);
    let path = prompt_export_path(bd, "zr", format);
    println!("Exporting... this may take a moment for deep levels.");
    finish_export(
        export::export_zr(bd, zr, format, path.clone(), max_level),
        &path,
        "Exported to",
        true,
    );
}

fn handle_acg_menu(bd: &BirthData, soa: &crate::soa::ChartSoA) {
    println!("\n--- ASTROCARTOGRAPHY ---");

    let gst_rad = compute_gst(soa.jd_ut);

    let mut targets: Vec<(&str, &crate::soa::BodyState)> = Vec::new();
    for body in &soa.planets {
        targets.push(("Planet", body));
    }
    for lot in &soa.lots {
        targets.push(("Lot", lot));
    }
    for mp in &soa.midpoints {
        targets.push(("Midpoint", mp));
    }

    if targets.is_empty() {
        println!("No bodies available for astrocartography.");
        return;
    }

    println!("Select a body (or 'P' for Spherical Parans):");
    for (i, (kind, body)) in targets.iter().enumerate() {
        println!("{:2}) [{}] {}", i + 1, kind, body.name);
    }
    println!(" P) Parans (Line Crossings & Latitude Bands)");
    println!(" Q) Cancel");

    let sel = prompt("> ");
    if sel.eq_ignore_ascii_case("q") {
        return;
    }
    if sel.eq_ignore_ascii_case("p") {
        handle_acg_parans_menu(bd, soa.jd_ut);
        return;
    }

    let Some(p_idx) = parse_one_based_index(&sel, targets.len()) else {
        println!("Invalid selection.");
        return;
    };

    let (_, planet) = targets[p_idx];

    println!("\nSelect Angle:");
    println!("1) MC (Midheaven) - Career, Public Image");
    println!("2) IC (Imum Coeli) - Home, Roots");
    println!("3) Asc (Ascendant) - Self, Identity");
    println!("4) Dsc (Descendant) - Relationships, Others");

    let angle_sel = prompt("> ");
    let angle = match angle_sel.trim() {
        "1" => PlanetAngle::Mc,
        "2" => PlanetAngle::Ic,
        "3" => PlanetAngle::Asc,
        "4" => PlanetAngle::Dsc,
        _ => {
            println!("Invalid selection.");
            return;
        }
    };

    let angle_code = match angle {
        PlanetAngle::Mc => "MC",
        PlanetAngle::Ic => "IC",
        PlanetAngle::Asc => "ASC",
        PlanetAngle::Dsc => "DSC",
    };
    let gst_deg = gst_rad.to_degrees();
    let mc_lon = ((planet.ra - gst_deg + 180.0).rem_euclid(360.0)) - 180.0;
    let explainer = acg::explain_acg_feature("line", Some(&planet.name), Some(angle_code), None, None, Some(planet.dec));
    println!("\n=== {} ===", explainer.title);
    println!("{}", explainer.subtitle);
    println!("Astronomy : {}", explainer.astronomy);
    println!("Astrology : {}", explainer.astrology);
    println!("Zenith    : lat {:.2}°, lon {:.2}° | Knowledgebase: {}", planet.dec, mc_lon, explainer.kb_slug);

    println!(
        "\nSearching for cities near {} on {:?} line...",
        planet.name, angle
    );

    let ra_rad = planet.ra.to_radians();
    let dec_rad = planet.dec.to_radians();

    let cfg = AcgConfig {
        ra_rad,
        dec_rad,
        gst_rad,
        angle,
    };

    let cities_iter = AllCities::new(&LOCATIONS_DB);
    let max_orb = 3.0;

    let hits_by_country =
        acg::find_acg_cities_by_country::<LocationProxy, AllCities>(cfg, cities_iter, max_orb);

    if hits_by_country.is_empty() {
        println!("No cities found within {} degrees orb.", max_orb);
        return;
    }

    println!("\nFound hits in {} countries:", hits_by_country.len());
    let mut countries: Vec<_> = hits_by_country.keys().collect();
    countries.sort();

    for (i, cc) in countries.iter().enumerate() {
        let count = hits_by_country.get(*cc).unwrap().len();
        println!("{:2}) {} ({} cities)", i + 1, cc, count);
    }

    println!("\nSelect country number to view cities, or 'Q' to quit.");
    let Some(c_idx) = prompt_list_index(countries.len()) else {
        return;
    };

    let cc = countries[c_idx];
    let hits = hits_by_country.get(cc).unwrap();

    let mut show_all = false;
    loop {
        println!(
            "\n--- Cities in {} near {} {:?} ---",
            cc, planet.name, angle
        );
        println!(
            "{:<35} {:<10} {:<10} {:<10}",
            "City", "Orb(°)", "Dist(km)", "Pop"
        );
        println!("{:-<65}", "");

        let count_to_show = if show_all { hits.len() } else { 20 };
        for hit in hits.iter().take(count_to_show) {
            let name_display = if hit.city.admin1_code().is_empty() {
                hit.city.name().to_string()
            } else {
                format!("{}, {}", hit.city.name(), hit.city.admin1_code())
            };

            println!(
                "{:<35} {:<10.2} {:<10.0} {:<10}",
                name_display,
                hit.orb_deg,
                hit.distance_km,
                hit.city.population()
            );
        }
        if !show_all && hits.len() > 20 {
            println!("... and {} more.", hits.len() - 20);
        }

        println!("\n(Press Enter to return, 'A' to show all, 'E' to export)");
        let choice = prompt("");

        if choice.eq_ignore_ascii_case("a") {
            show_all = true;
            continue;
        } else if choice.eq_ignore_ascii_case("e") {
            handle_acg_export(bd, planet, angle, hits);
            // After export, we stay in the loop
            continue;
        }

        break;
    }
}

fn handle_acg_export(
    bd: &BirthData,
    planet: &crate::soa::BodyState,
    angle: PlanetAngle,
    hits: &[acg::CityHit<LocationProxy>],
) {
    let Some(format) = prompt_export_format("EXPORT ACG HITS", false) else {
        return;
    };
    let limit_raw = prompt("Limit number of cities (Enter for all, or type number):");
    let limit = if limit_raw.trim().is_empty() {
        None
    } else {
        limit_raw.parse::<usize>().ok().or_else(|| {
            println!("Invalid number, exporting all.");
            None
        })
    };
    let suffix = format!(
        "{}_{}_acg",
        planet.name.to_lowercase(),
        format!("{:?}", angle).to_lowercase()
    );
    let path = prompt_export_path(bd, &suffix, format);
    finish_export(
        export::export_acg_hits(hits, format, path.clone(), limit),
        &path,
        "Exported to",
        true,
    );
}

fn handle_acg_parans_menu(bd: &BirthData, jd_ut: f64) {
    let parans = crate::analysis::compute_acg_parans(jd_ut, &[]);
    if parans.is_empty() {
        println!("No spherical parans computed for this chart.");
        return;
    }

    let concept = acg::explain_acg_feature("concept", Some("parans"), None, None, None, None);
    println!("\n=== {} ===", concept.title);
    println!("{}", concept.astronomy);
    println!("Knowledgebase: {}\n", concept.kb_slug);

    let mut show_all = false;
    loop {
        let count_to_show = if show_all { parans.len() } else { 25.min(parans.len()) };
        println!(
            "{:<18} {:<18} {:>8} {:>9} {:<24} {:>7}  {}",
            "Line A", "Line B", "Lat", "Lon", "Nearest City", "Dist", "Latitude Band"
        );
        println!("{:-<105}", "");
        for p in parans.iter().take(count_to_show) {
            let la = format!("{} {}", p.planet_a, p.angle_a);
            let lb = format!("{} {}", p.planet_b, p.angle_b);
            let city = if p.nearest_country.is_empty() {
                p.nearest_city.clone()
            } else {
                format!("{}, {}", p.nearest_city, p.nearest_country)
            };
            println!(
                "{:<18} {:<18} {:>7.2}° {:>8.2}° {:<24} {:>5.0}km  {}",
                la,
                lb,
                p.lat,
                p.lon,
                city,
                p.distance_km,
                p.major_cities.join(", ")
            );
        }
        if !show_all && parans.len() > count_to_show {
            println!("... and {} more parans.", parans.len() - count_to_show);
        }

        println!("\n(Enter to return, 'A' to show all, 'E' to export)");
        let choice = prompt("");
        if choice.eq_ignore_ascii_case("a") {
            show_all = true;
            continue;
        } else if choice.eq_ignore_ascii_case("e") {
            handle_acg_parans_export(bd, &parans);
            continue;
        }
        break;
    }
}

fn handle_acg_parans_export(bd: &BirthData, parans: &[acg::AcgParan]) {
    let Some(format) = prompt_export_format("EXPORT ACG PARANS", true) else {
        return;
    };
    let path = prompt_export_path(bd, "acg_parans", format);
    finish_export(
        export::export_acg_parans(parans, format, path.clone(), None),
        &path,
        "Exported parans to",
        false,
    );
}

fn run_acg_on_case(_path: &PathBuf, case: &CaseFile) {
    let Some((_, stored)) = select_case_chart(case) else {
        return;
    };
    let Some((fake_bd, soa)) = reconstruct_stored_chart(stored) else {
        return;
    };
    handle_acg_menu(&fake_bd, &soa);
}

pub fn handle_compute_case(path: &str) -> RecoveryResult<()> {
    let content = fs::read_to_string(path).unwrap_or_else(|_| panic!("Failed to read {}", path));
    
    // First try parsing as the new CaseFile format
    if let Ok(case) = toml::from_str::<CaseFile>(&content) {
        if !case.charts.is_empty() {
            // Already has charts? Let's just output the first chart as JSON
            let json = serde_json::to_string(&case.charts[0]).unwrap();
            println!("{}", json);
            return RecoveryResult::Success(());
        }
    }

    // Try parsing as legacy or calculate from scratch
    let value = content.parse::<toml::Value>().unwrap();
    
    let name = value.get("name").and_then(|v| v.as_str()).map(|s| s.to_string());
    
    let birth = value.get("birth").expect("No [birth] block found in legacy case");
    let date_str = birth.get("date").and_then(|v| v.as_str()).unwrap_or("");
    let time_str = birth.get("time").and_then(|v| v.as_str()).unwrap_or("");
    let loc_str = birth.get("location").and_then(|v| v.as_str()).unwrap_or("");

    let date = crate::input::parse_date(date_str).unwrap();
    let time = crate::input::parse_time(time_str).unwrap_or(BirthTime::Unknown);
    
    let location = if loc_str.is_empty() {
        None
    } else {
        crate::location::find_city(loc_str)
    };

    let bd = BirthData {
        name,
        date,
        time,
        location: location.clone(),
        pronouns: None,
    };

    let chart_options = ChartOptions::default();

    let ctx = crate::runtime::ExecCtx::root(crate::runtime::OperationType::Other("CLI compute"));
    match compute_chart_from_birth(&bd, location.as_ref(), &chart_options, &ctx) {
        RecoveryResult::Success((chart, soa)) | RecoveryResult::Recovered { data: (chart, soa), .. } => {
            let stored = make_stored_chart(&bd, &location, &chart, &soa);
            let json = serde_json::to_string(&stored).unwrap();
            println!("{}", json);
            RecoveryResult::Success(())
        }
        RecoveryResult::Fatal(e) => RecoveryResult::Fatal(e),
        _ => RecoveryResult::Success(()),
    }
}

fn handle_investigative_vault_menu() {
    loop {
        let cases = crate::cases::list_cases();
        println!("\n=== INVESTIGATIVE CASE VAULT ({}) ===", cases.len());
        for (i, c) in cases.iter().enumerate() {
            println!(
                "{:2}) [{}] {}  —  {} chart(s), {} note(s), {} ZR, {} media",
                i + 1,
                c.category.to_uppercase(),
                c.title,
                c.chart_count,
                c.note_count,
                c.zr_count,
                c.media_count
            );
        }
        println!("N) Create New Investigative Case");
        println!("I) Import Shared Chart / Case (QR URI or Image File)");
        println!("Q) Back");

        let sel = prompt("> ");
        if sel.eq_ignore_ascii_case("q") {
            return;
        }
        if sel.eq_ignore_ascii_case("i") {
            handle_import_share_menu(None);
            continue;
        }
        if sel.eq_ignore_ascii_case("n") {
            let title = prompt("Case title:");
            let cat = prompt("Category (person/relationship/event/mundane/investigation) [person]:");
            let summary = prompt("Summary (optional):");
            match crate::cases::create_case(
                &title,
                if cat.trim().is_empty() { "person" } else { &cat },
                &summary,
                vec![],
                None,
                None,
            ) {
                Ok(c) => handle_open_investigative_case(&c.id),
                Err(e) => eprintln!("Create failed: {e}"),
            }
            continue;
        }
        if let Ok(idx) = sel.parse::<usize>() {
            if idx >= 1 && idx <= cases.len() {
                let id = cases[idx - 1].id.clone();
                handle_open_investigative_case(&id);
            }
        }
    }
}

fn handle_open_investigative_case(case_id: &str) {
    loop {
        let Some(case) = crate::cases::get_case(case_id) else {
            println!("Case no longer exists.");
            return;
        };
        println!(
            "\n--- CASE: {} [{}] ---\nSummary: {}",
            case.title,
            case.category.to_uppercase(),
            if case.summary.is_empty() { "(none)" } else { &case.summary }
        );
        println!("Charts ({}):", case.charts.len());
        for (i, ch) in case.charts.iter().enumerate() {
            println!(
                "  {}. {} [{}] {} ({}) {}",
                i + 1,
                ch.label,
                ch.role,
                ch.date_display,
                ch.location_name.as_deref().unwrap_or("No location"),
                if ch.has_houses { "HOUSES" } else { "HOUSELESS" }
            );
        }
        println!("Notes: {} | Saved ZR: {} | Media: {}", case.notes.len(), case.zr_pages.len(), case.media.len());
        println!("\nA) Add Chart  N) Add Note  M) Attach Media  C) Compare 2 Charts  Y) Year Breakdown  P) Planetarium  Q) Share QR / Bundle  I) Import Share / Bundle  D) Cast Stage  B) Back");
        let cmd = prompt("> ").to_ascii_uppercase();
        match cmd.as_str() {
            "B" => return,
            "M" => {
                let path = prompt("Media file path:");
                let caption = prompt("Caption (optional):");
                if let Err(e) = crate::cases::attach_case_media(case_id, &path, &caption) {
                    eprintln!("Attach media failed: {e}");
                }
            }
            "Q" => handle_export_share_menu(&case),
            "I" => handle_import_share_menu(Some(case_id)),
            "D" => {
                let st = crate::cast::get_cast_stage_state();
                println!(
                    "\n=== CAST STAGE STATUS ===\nConnected: {} ({}) '{}' | Mode: {} | Frozen: {} | Revision: {}",
                    st.connected,
                    st.transport,
                    st.device_name,
                    st.view_mode,
                    st.frozen,
                    st.revision
                );
            }
            "A" => {
                let label = prompt("Chart label:");
                let role = prompt("Role (natal/partner/event/transit/year_profile) [natal]:");
                let year: i32 = prompt("Year (YYYY):").parse().unwrap_or(2000);
                let month_s = prompt("Month (1-12, blank for Year-Only):");
                let month = month_s.trim().parse::<u32>().ok();
                let day = if month.is_some() {
                    prompt("Day (1-31, blank for Month-Only):").trim().parse::<u32>().ok()
                } else {
                    None
                };
                let ttype = if day.is_some() {
                    prompt("Time type (EXACT/SUNRISE/NOON/UNKNOWN) [UNKNOWN]:")
                } else {
                    "UNKNOWN".to_string()
                };
                let tstr = if ttype.eq_ignore_ascii_case("EXACT") {
                    Some(prompt("Time (HH:MM):"))
                } else {
                    None
                };
                let loc = prompt("Location (city/state/country, blank for none):");
                let input = crate::cases::CaseChartInput {
                    id: None,
                    label: if label.trim().is_empty() { "Chart".to_string() } else { label },
                    role: if role.trim().is_empty() { "natal".to_string() } else { role },
                    pronouns: None,
                    year,
                    month,
                    day,
                    time_type: if ttype.trim().is_empty() { "UNKNOWN".to_string() } else { ttype },
                    time_str: tstr,
                    location_name: if loc.trim().is_empty() { None } else { Some(loc) },
                    timezone: None,
                    lat: None,
                    lon: None,
                    hsys: "W".to_string(),
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    ..Default::default()
                };
                if let Err(e) = crate::cases::upsert_case_chart(case_id, input) {
                    eprintln!("Failed to add chart: {e}");
                }
            }
            "N" => {
                let title = prompt("Note title:");
                let body = prompt("Note content:");
                if let Err(e) = crate::cases::upsert_case_note(case_id, None, &title, &body, None, false) {
                    eprintln!("Failed to save note: {e}");
                }
            }
            "C" => {
                if case.charts.len() < 2 {
                    println!("Need at least 2 charts in the case to compare.");
                    continue;
                }
                let ia = prompt("Index of Chart A:").parse::<usize>().unwrap_or(1).saturating_sub(1);
                let ib = prompt("Index of Chart B:").parse::<usize>().unwrap_or(2).saturating_sub(1);
                if ia >= case.charts.len() || ib >= case.charts.len() {
                    println!("Invalid chart index.");
                    continue;
                }
                let to_q = |ch: &crate::cases::CaseChartRecord| crate::sparse::SparseChartQuery {
                    year: ch.year,
                    month: ch.month,
                    day: ch.day,
                    time_type: ch.time_type.clone(),
                    time_str: ch.time_str.clone(),
                    location_name: ch.location_name.clone(),
                    lat: ch.lat,
                    lon: ch.lon,
                    timezone: ch.timezone.clone(),
                    hsys: ch.hsys.clone(),
                    sidereal_ayanamsa: ch.sidereal_ayanamsa,
                    body_ids: vec![],
                    sidereal_config: ch.sidereal_config.clone(),
                };
                let cmp = crate::sparse::compute_chart_comparison(&to_q(&case.charts[ia]), &to_q(&case.charts[ib]));
                println!("\n=== COMPARISON: {} vs {} ===", case.charts[ia].label, case.charts[ib].label);
                for asp in cmp.cross_aspects.iter().take(20) {
                    println!(
                        "  A:{} {:<11} B:{}  (orb {:.2}°){}",
                        asp.body_a,
                        asp.aspect_name,
                        asp.body_b,
                        asp.orb_deg,
                        if asp.certain { "" } else { " [TIME-DEPENDENT]" }
                    );
                }
            }
            "Y" => {
                let yr = case.charts.first().map(|c| c.year);
                handle_year_ephemeris_menu(yr);
            }
            "P" => {
                if let Some(ch) = case.charts.first() {
                    handle_planetarium_snapshot_menu(Some(ch.jd_ut), ch.lat, ch.lon);
                } else {
                    handle_planetarium_snapshot_menu(None, None, None);
                }
            }
            _ => {}
        }
    }
}

fn handle_year_ephemeris_menu(default_year: Option<i32>) {
    let yr_str = prompt(&format!(
        "Enter Year (YYYY) [{}]:",
        default_year.unwrap_or(2024)
    ));
    let year: i32 = yr_str.trim().parse().unwrap_or_else(|_| default_year.unwrap_or(2024));
    let loc_str = prompt("Optional location for eclipse horizon visibility (blank to skip):");
    let (lat, lon) = if loc_str.trim().is_empty() {
        (None, None)
    } else {
        location::find_city(loc_str.trim())
            .map(|l| (Some(l.latitude), Some(l.longitude)))
            .unwrap_or((None, None))
    };

    let data = crate::sparse::compute_year_ephemeris(year, lat, lon, None, &[]);
    println!("\n=== YEAR EPHEMERIS: {} ===", data.year);
    if let Some(note) = &data.location_notes {
        println!("{note}");
    }
    println!("\n--- Annual Outer Residencies & Retrogrades ---");
    for b in &data.annual_bodies {
        if matches!(b.name.as_str(), "Jupiter" | "Saturn" | "Uranus" | "Neptune" | "Pluto" | "Chiron" | "True Node") {
            let signs: Vec<String> = b
                .sign_residencies
                .iter()
                .map(|r| format!("{} ({:.0}%)", r.sign_name, r.share_pct))
                .collect();
            println!("{:<10} : {} | {} Rx window(s)", b.name, signs.join(", "), b.retrograde_windows.len());
        }
    }
    println!("\n--- Month-by-Month Events ---");
    for m in &data.months {
        println!("\n[{}] {}", m.month_name.to_uppercase(), m.fast_body_signs.join(" | "));
        for ev in &m.events {
            println!("  {}  [{:<8}] {} — {}", ev.utc_date, ev.category, ev.title, ev.detail);
        }
    }
}

fn handle_planetarium_snapshot_menu(jd_opt: Option<f64>, lat: Option<f64>, lon: Option<f64>) {
    let jd = jd_opt.unwrap_or_else(crate::ops::utc_now_jd);
    let frame = crate::planetarium::compute_planetarium_frame(jd, lat, lon, "W", &[]);
    println!("\n=== PARABOLA PLANETARIUM SNAPSHOT (JD {:.5}) ===", frame.jd_ut);
    println!(
        "LST: {:.2}° | Obliquity: {:.3}° | Sun Alt: {:.2}° | Stars: {}",
        frame.lst_deg,
        frame.true_obliquity_deg,
        frame.sun_altitude_deg,
        frame.stars.len()
    );
    println!(
        "{:<10} {:<11} {:>7} {:>8} {:>8} {:>6} {:>7}  {}",
        "Body", "EclSign", "Az(°)", "Alt(°)", "Phase%", "Mag", "DistAU", "HelioXYZ(AU)"
    );
    println!("{:-<90}", "");
    for b in &frame.bodies {
        println!(
            "{:<10} {:<11} {:>7.2} {:>8.2} {:>7.0}% {:>6.2} {:>7.3}  ({:.3}, {:.3}, {:.3})",
            b.name,
            b.sign_name,
            b.azimuth_deg,
            b.altitude_deg,
            b.phase_fraction * 100.0,
            b.visual_mag,
            b.dist_au,
            b.helio_x_au,
            b.helio_y_au,
            b.helio_z_au
        );
    }
}

fn handle_export_share_menu(case: &crate::cases::InvestigationCase) {
    println!("\nShare target:");
    println!("  0) Entire Case ({})", case.title);
    for (i, ch) in case.charts.iter().enumerate() {
        println!("  {}) Chart: {} [{}]", i + 1, ch.label, ch.date_display);
    }
    let choice: usize = prompt("Selection [0]:").parse().unwrap_or(0);
    let bundle_res = if choice == 0 {
        crate::share::encode_case_share_qr(&case.id, true, true)
    } else if let Some(ch) = case.charts.get(choice - 1) {
        crate::share::encode_chart_share_qr(Some(&case.id), Some(&ch.id), None)
    } else {
        println!("Invalid selection.");
        return;
    };

    let themes = crate::share::get_qr_themes();
    println!("\nQR Visual Theme:");
    for (i, t) in themes.iter().enumerate() {
        println!("  {}) {} [{}] — {}", i + 1, t.name, t.category, t.tagline);
    }
    let theme_choice: usize = prompt("Theme [1]:").parse().unwrap_or(1);
    let selected_theme = themes
        .get(theme_choice.saturating_sub(1))
        .unwrap_or(&themes[0]);

    match bundle_res {
        Ok(bundle) => {
            println!(
                "\n=== QR SHARE: {} ({}) • Theme: {} • Hash {} • {} byte(s) ===",
                bundle.title,
                bundle.kind.to_uppercase(),
                selected_theme.name,
                bundle.hash8,
                bundle.compressed_bytes
            );
            if bundle.omitted_media_count > 0 {
                println!(
                    "Note: {} attached media file(s) excluded from compact QR payload.",
                    bundle.omitted_media_count
                );
            }
            for frame in &bundle.frames {
                println!("\n--- Frame {}/{} ---", frame.index, frame.total);
                println!(
                    "{}",
                    crate::share::render_qr_unicode_themed(
                        frame,
                        &bundle.title,
                        &bundle.hash8,
                        Some(&selected_theme.id),
                    )
                );
                println!("{}", frame.uri);
            }
            let png_out = prompt("Save themed QR PNG to path (blank to skip):");
            let png_trimmed = png_out.trim();
            if !png_trimmed.is_empty() {
                match crate::share::render_qr_themed_png_file(
                    &bundle,
                    0,
                    Some(&selected_theme.id),
                    png_trimmed,
                ) {
                    Ok(saved) => println!("Saved '{}' themed QR PNG -> {}", selected_theme.name, saved),
                    Err(e) => eprintln!("Failed to export themed QR PNG: {e}"),
                }
            }
            let bundle_out = prompt("Export portable .parabola bundle for AirDrop / Quick Share (blank to skip):");
            let bundle_trimmed = bundle_out.trim();
            if !bundle_trimmed.is_empty() {
                let chart_id_opt = if choice > 0 {
                    case.charts.get(choice - 1).map(|c| c.id.as_str())
                } else {
                    None
                };
                match crate::share::export_share_bundle_file(
                    Some(&case.id),
                    chart_id_opt,
                    None,
                    true,
                    true,
                    bundle_trimmed,
                ) {
                    Ok((saved, title, hash8)) => {
                        println!("Exported .parabola bundle '{title}' (#{hash8}) -> {saved}");
                    }
                    Err(e) => eprintln!("Failed to export .parabola bundle: {e}"),
                }
            }
        }
        Err(e) => eprintln!("QR share failed: {e}"),
    }
}

fn handle_import_share_menu(target_case_id: Option<&str>) {
    println!("\nImport source:");
    println!("  1) Paste parabola://v1/... URI(s)");
    println!("  2) Decode QR image file (PNG/JPG/WebP)");
    println!("  3) Import portable .parabola bundle file (AirDrop / Quick Share)");
    let mode = prompt("> ");
    let mut payloads: Vec<String> = Vec::new();
    if mode.trim() == "3" {
        let p = prompt("Path to .parabola file:");
        if !p.trim().is_empty() {
            match std::fs::read_to_string(p.trim()) {
                Ok(raw) => payloads.push(raw),
                Err(e) => eprintln!("Failed to read .parabola file: {e}"),
            }
        }
    } else if mode.trim() == "2" {
        loop {
            let p = prompt("QR image path (blank when done):");
            if p.trim().is_empty() {
                break;
            }
            match crate::share::decode_qr_image_file(p.trim()) {
                Ok(found) => {
                    println!("Decoded {} payload(s).", found.len());
                    payloads.extend(found);
                }
                Err(e) => eprintln!("Decode failed: {e}"),
            }
        }
    } else {
        println!("Paste parabola:// URI line(s), then enter an empty line:");
        loop {
            let line = prompt("");
            if line.trim().is_empty() {
                break;
            }
            payloads.push(line);
        }
    }
    if payloads.is_empty() {
        return;
    }

    match crate::share::inspect_share_payload(&payloads) {
        Ok(crate::share::ShareInspection::Incomplete {
            hash8,
            received_parts,
            total_parts,
        }) => {
            println!(
                "Incomplete multipart QR ({}): captured {:?} / {} frames.",
                hash8, received_parts, total_parts
            );
        }
        Ok(crate::share::ShareInspection::Ready {
            kind,
            hash8,
            title,
            subtitle,
            omitted_media_count,
            ..
        }) => {
            println!(
                "\nVerified [{}] '{}' ({}) • Hash {}",
                kind.to_uppercase(),
                title,
                subtitle,
                hash8
            );
            if omitted_media_count > 0 {
                println!("Original case had {omitted_media_count} media file(s) not bundled in QR.");
            }
            let confirm = prompt("Import now? [y/N]:");
            if confirm.eq_ignore_ascii_case("y") || confirm.eq_ignore_ascii_case("yes") {
                match crate::share::import_share_payload(&payloads, target_case_id) {
                    Ok(c) => println!("Imported into case '{}' ({})", c.title, c.id),
                    Err(e) => eprintln!("Import failed: {e}"),
                }
            }
        }
        Err(e) => eprintln!("Invalid share payload: {e}"),
    }
}
