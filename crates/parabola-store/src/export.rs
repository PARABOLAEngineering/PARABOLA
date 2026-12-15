use crate::BirthData;
use crate::location::Location;
use crate::soa::ChartSoA;
use crate::zr::{ZRPeriod, ZRResult, compute_subperiods};
use serde_json;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportFormat {
    Txt,
    Csv,
    Json,
    Markdown,
}

impl ExportFormat {
    pub fn extension(&self) -> &'static str {
        match self {
            ExportFormat::Txt => "txt",
            ExportFormat::Csv => "csv",
            ExportFormat::Json => "json",
            ExportFormat::Markdown => "md",
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s.to_lowercase().as_str() {
            "txt" => Some(ExportFormat::Txt),
            "csv" => Some(ExportFormat::Csv),
            "json" => Some(ExportFormat::Json),
            "md" | "markdown" => Some(ExportFormat::Markdown),
            _ => None,
        }
    }
}

pub fn export_chart(
    bd: &BirthData,
    loc: &Option<Location>,
    soa: &ChartSoA,
    format: ExportFormat,
    path: PathBuf,
) -> std::io::Result<()> {
    let content = match format {
        ExportFormat::Txt => format_chart_txt(bd, loc, soa),
        ExportFormat::Csv => format_chart_csv(bd, loc, soa),
        ExportFormat::Json => format_chart_json(bd, loc, soa),
        ExportFormat::Markdown => format_chart_md(bd, loc, soa),
    };
    fs::write(path, content)
}

fn format_chart_txt(bd: &BirthData, loc: &Option<Location>, soa: &ChartSoA) -> String {
    let mut s = String::new();
    s.push_str("--- BIRTH DATA ---\n");
    s.push_str(&format!("Name: {:?}\n", bd.name));
    if let Some(p) = &bd.pronouns {
        s.push_str(&format!("Pronouns: {}\n", p));
    }
    s.push_str(&format!("Date: {}\n", bd.date));
    s.push_str(&format!("Time: {:?}\n", bd.time));
    if let Some(l) = loc {
        s.push_str(&format!("Location: {}\n", l.name));
    }

    s.push_str("\n--- PLANETS ---\n");
    for p in &soa.planets {
        s.push_str(&format!(
            "{:<10} {:>8.4}°  {:?} {:02}°{:02}'{:02}\"  (dist={:.4})\n",
            p.name,
            p.lon,
            p.position.sign,
            p.position.degrees,
            p.position.minutes,
            p.position.seconds,
            p.dist
        ));
    }

    if let Some(houses) = &soa.houses {
        s.push_str("\n--- HOUSES ---\n");
        for (i, cusp) in houses.iter().enumerate() {
            s.push_str(&format!("House {:2}: {:>8.4}°\n", i + 1, cusp));
        }
    }

    s.push_str("\n--- LOTS ---\n");
    if soa.lots.is_empty() {
        s.push_str("(No lots calculated)\n");
    } else {
        for lot in &soa.lots {
            s.push_str(&format!(
                "{:<10} {:>8.4}°  {:?} {:02}°{:02}'{:02}\"\n",
                lot.name,
                lot.lon,
                lot.position.sign,
                lot.position.degrees,
                lot.position.minutes,
                lot.position.seconds
            ));
        }
    }

    s.push_str("\n--- MIDPOINTS ---\n");
    if soa.midpoints.is_empty() {
        s.push_str("(No midpoints calculated)\n");
    } else {
        for mp in &soa.midpoints {
            s.push_str(&format!(
                "{:<15} {:>8.4}°  {:?} {:02}°{:02}'{:02}\"\n",
                mp.name,
                mp.lon,
                mp.position.sign,
                mp.position.degrees,
                mp.position.minutes,
                mp.position.seconds
            ));
        }
    }
    s
}

fn format_chart_csv(_bd: &BirthData, _loc: &Option<Location>, soa: &ChartSoA) -> String {
    let mut s = String::new();
    s.push_str("Type,Name,Longitude,Sign,Degrees,Minutes,Seconds,Distance\n");
    for p in &soa.planets {
        s.push_str(&format!(
            "Planet,{},{:.6},{:?},{},{},{},{:.6}\n",
            p.name,
            p.lon,
            p.position.sign,
            p.position.degrees,
            p.position.minutes,
            p.position.seconds,
            p.dist
        ));
    }
    if let Some(houses) = &soa.houses {
        for (i, cusp) in houses.iter().enumerate() {
            s.push_str(&format!("House,{},{:.6},,,,\n", i + 1, cusp));
        }
    }
    for lot in &soa.lots {
        s.push_str(&format!(
            "Lot,{},{:.6},{:?},{},{},{},\n",
            lot.name,
            lot.lon,
            lot.position.sign,
            lot.position.degrees,
            lot.position.minutes,
            lot.position.seconds
        ));
    }
    for mp in &soa.midpoints {
        s.push_str(&format!(
            "Midpoint,{},{:.6},{:?},{},{},{},\n",
            mp.name,
            mp.lon,
            mp.position.sign,
            mp.position.degrees,
            mp.position.minutes,
            mp.position.seconds
        ));
    }
    s
}

fn format_chart_json(bd: &BirthData, loc: &Option<Location>, soa: &ChartSoA) -> String {
    // We can just serialize the whole structure if we want, but let's make a nice wrapper
    #[derive(serde::Serialize)]
    struct ChartExport<'a> {
        birth_data: &'a BirthData,
        location: &'a Option<Location>,
        planets: &'a Vec<crate::soa::BodyState>,
        houses: &'a Option<Vec<f64>>,
        lots: &'a Vec<crate::soa::BodyState>,
        #[serde(default)]
        midpoints: &'a Vec<crate::soa::BodyState>,
    }
    let export = ChartExport {
        birth_data: bd,
        location: loc,
        planets: &soa.planets,
        houses: &soa.houses,
        lots: &soa.lots,
        midpoints: &soa.midpoints,
    };
    serde_json::to_string_pretty(&export).unwrap_or_default()
}

fn format_chart_md(bd: &BirthData, loc: &Option<Location>, soa: &ChartSoA) -> String {
    let mut s = String::new();
    s.push_str("# Birth Chart\n\n");
    s.push_str("## Birth Data\n");
    s.push_str(&format!("- **Name**: {:?}\n", bd.name));
    s.push_str(&format!("- **Date**: {}\n", bd.date));
    s.push_str(&format!("- **Time**: {:?}\n", bd.time));
    if let Some(l) = loc {
        s.push_str(&format!("- **Location**: {}\n", l.name));
    }

    s.push_str("\n## Planets\n");
    s.push_str("| Name | Longitude | Sign | Position | Distance |\n");
    s.push_str("|---|---|---|---|---|\n");
    for p in &soa.planets {
        s.push_str(&format!(
            "| {} | {:.4}° | {:?} | {}°{}'{}\" | {:.4} |\n",
            p.name,
            p.lon,
            p.position.sign,
            p.position.degrees,
            p.position.minutes,
            p.position.seconds,
            p.dist
        ));
    }

    if let Some(houses) = &soa.houses {
        s.push_str("\n## Houses\n");
        s.push_str("| House | Cusp |\n");
        s.push_str("|---|---|\n");
        for (i, cusp) in houses.iter().enumerate() {
            s.push_str(&format!("| {} | {:.4}° |\n", i + 1, cusp));
        }
    }

    s.push_str("\n## Lots\n");
    if soa.lots.is_empty() {
        s.push_str("(No lots calculated)\n");
    } else {
        s.push_str("| Name | Longitude | Sign | Position |\n");
        s.push_str("|---|---|---|---|\n");
        for lot in &soa.lots {
            s.push_str(&format!(
                "| {} | {:.4}° | {:?} | {}°{}'{}\" |\n",
                lot.name,
                lot.lon,
                lot.position.sign,
                lot.position.degrees,
                lot.position.minutes,
                lot.position.seconds
            ));
        }
    }

    s.push_str("\n## Midpoints\n");
    if soa.midpoints.is_empty() {
        s.push_str("(No midpoints calculated)\n");
    } else {
        s.push_str("| Name | Longitude | Sign | Position |\n");
        s.push_str("|---|---|---|---|\n");
        for mp in &soa.midpoints {
            s.push_str(&format!(
                "| {} | {:.4}° | {:?} | {}°{}'{}\" |\n",
                mp.name,
                mp.lon,
                mp.position.sign,
                mp.position.degrees,
                mp.position.minutes,
                mp.position.seconds
            ));
        }
    }
    s
}

// --- ZR Export ---

pub fn export_zr(
    bd: &BirthData,
    zr: &ZRResult,
    format: ExportFormat,
    path: PathBuf,
    max_level: u8,
) -> std::io::Result<()> {
    // We'll generate a flat list of items for CSV, or a nested structure for JSON.
    // For TXT/MD, we can use indentation.

    // First, let's gather all data into a recursive structure or a flat list depending on format.
    // But since the tree is huge, we should stream it or build it carefully.
    // For simplicity, let's build a string buffer.

    let mut content = String::new();

    match format {
        ExportFormat::Txt => {
            content.push_str(&format!("Zodiacal Releasing Export for {:?}\n", bd.name));
            content.push_str(&format!("Max Level: {}\n\n", max_level));
            recurse_zr_txt(&mut content, bd, &zr.l1, 1, max_level);
        }
        ExportFormat::Csv => {
            content.push_str("Level,ParentIndex,Index,Sign,Ruler,Start,End,IsLob\n");
            recurse_zr_csv(&mut content, bd, &zr.l1, 1, max_level, -1); // -1 for no parent
        }
        ExportFormat::Json => {
            // For JSON, we need to build a struct tree.
            let tree = build_zr_tree(&zr.l1, 1, max_level);
            content = serde_json::to_string_pretty(&tree).unwrap_or_default();
        }
        ExportFormat::Markdown => {
            content.push_str(&format!("# Zodiacal Releasing for {:?}\n\n", bd.name));
            recurse_zr_md(&mut content, bd, &zr.l1, 1, max_level);
        }
    }

    fs::write(path, content)
}

fn recurse_zr_txt(
    buf: &mut String,
    bd: &BirthData,
    periods: &[ZRPeriod],
    level: u8,
    max_level: u8,
) {
    for p in periods {
        let indent = "  ".repeat((level - 1) as usize);
        let start = format_in_location(p.start, &bd.location);
        let end = format_in_location(p.end, &bd.location);
        let lob = if p.is_lob { " (LoB)" } else { "" };

        buf.push_str(&format!(
            "{}L{}: {:?} ({} -> {}){}\n",
            indent, level, p.sign, start, end, lob
        ));

        if level < max_level {
            let subs = compute_subperiods(std::slice::from_ref(p), level + 1);
            recurse_zr_txt(buf, bd, &subs, level + 1, max_level);
        }
    }
}

fn recurse_zr_csv(
    buf: &mut String,
    bd: &BirthData,
    periods: &[ZRPeriod],
    level: u8,
    max_level: u8,
    parent_idx: i64,
) {
    for (i, p) in periods.iter().enumerate() {
        let start = format_in_location(p.start, &bd.location);
        let end = format_in_location(p.end, &bd.location);

        // We can use a unique ID for parent tracking if we want, but simple index is tricky across levels.
        // Let's just output the raw data.
        buf.push_str(&format!(
            "{},{},{},{:?},{:?},{},{},{}\n",
            level, parent_idx, i, p.sign, p.ruler, start, end, p.is_lob
        ));

        if level < max_level {
            let subs = compute_subperiods(std::slice::from_ref(p), level + 1);
            // We can't easily link parent_idx in a flat CSV without a global ID system.
            // For now, let's just use the current index `i` as parent_idx for the next level,
            // but note that this is only unique within the siblings.
            // A true relational CSV would need unique IDs for every period.
            // Let's keep it simple.
            recurse_zr_csv(buf, bd, &subs, level + 1, max_level, i as i64);
        }
    }
}

fn recurse_zr_md(buf: &mut String, bd: &BirthData, periods: &[ZRPeriod], level: u8, max_level: u8) {
    for p in periods {
        let indent = "  ".repeat((level - 1) as usize);
        let start = format_in_location(p.start, &bd.location);
        let end = format_in_location(p.end, &bd.location);
        let lob = if p.is_lob { " **(LoB)**" } else { "" };

        buf.push_str(&format!(
            "{}- **L{}**: {:?} ({} -> {}){}\n",
            indent, level, p.sign, start, end, lob
        ));

        if level < max_level {
            let subs = compute_subperiods(std::slice::from_ref(p), level + 1);
            recurse_zr_md(buf, bd, &subs, level + 1, max_level);
        }
    }
}

#[derive(serde::Serialize)]
struct ZRNode {
    level: u8,
    sign: crate::zodiac::Sign,
    ruler: crate::zr::Planet,
    start: String,
    end: String,
    is_lob: bool,
    subperiods: Vec<ZRNode>,
}

fn build_zr_tree(periods: &[ZRPeriod], level: u8, max_level: u8) -> Vec<ZRNode> {
    let mut nodes = Vec::new();
    for p in periods {
        let mut node = ZRNode {
            level,
            sign: p.sign,
            ruler: p.ruler,
            start: p.start.to_string(), // Keep ISO for JSON
            end: p.end.to_string(),
            is_lob: p.is_lob,
            subperiods: Vec::new(),
        };

        if level < max_level {
            let subs = compute_subperiods(std::slice::from_ref(p), level + 1);
            node.subperiods = build_zr_tree(&subs, level + 1, max_level);
        }
        nodes.push(node);
    }
    nodes
}

use crate::acg::{CityHit, CityRecord};

pub fn export_acg_hits<C: CityRecord>(
    hits: &[CityHit<C>],
    format: ExportFormat,
    path: PathBuf,
    limit: Option<usize>,
) -> std::io::Result<()> {
    // Filter/Sort is already done by caller usually, but we apply limit here.
    let limit = limit.unwrap_or(hits.len());
    let data = hits.iter().take(limit).collect::<Vec<_>>();

    let content = match format {
        ExportFormat::Txt => format_acg_txt(&data),
        ExportFormat::Csv => format_acg_csv(&data),
        ExportFormat::Json => format_acg_json(&data),
        ExportFormat::Markdown => format_acg_md(&data),
    };

    fs::write(path, content)
}

fn format_acg_txt<C: CityRecord>(hits: &[&CityHit<C>]) -> String {
    let mut s = String::new();
    s.push_str(&format!(
        "{:<30} {:<5} {:<5} {:<10} {:<10} {:<10}\n",
        "City", "St", "CC", "Orb(deg)", "Dist(km)", "Pop"
    ));
    s.push_str(&"-".repeat(70));
    s.push('\n');
    for hit in hits {
        s.push_str(&format!(
            "{:<30} {:<5} {:<5} {:<10.4} {:<10.0} {:<10}\n",
            hit.city.name(),
            hit.city.admin1_code(),
            hit.city.country_code(),
            hit.orb_deg,
            hit.distance_km,
            hit.city.population()
        ));
    }
    s
}

fn format_acg_csv<C: CityRecord>(hits: &[&CityHit<C>]) -> String {
    let mut s = String::new();
    s.push_str("City,State,Country,OrbDeg,DistanceKm,Population\n");
    for hit in hits {
        s.push_str(&format!(
            "\"{}\",\"{}\",\"{}\",{},{},{}\n",
            hit.city.name(),
            hit.city.admin1_code(),
            hit.city.country_code(),
            hit.orb_deg,
            hit.distance_km,
            hit.city.population()
        ));
    }
    s
}

fn format_acg_json<C: CityRecord>(hits: &[&CityHit<C>]) -> String {
    #[derive(serde::Serialize)]
    struct AcgExportItem {
        city: String,
        state: String,
        country: String,
        orb_deg: f64,
        distance_km: f64,
        population: u32,
    }

    let items: Vec<AcgExportItem> = hits
        .iter()
        .map(|h| AcgExportItem {
            city: h.city.name().to_string(),
            state: h.city.admin1_code().to_string(),
            country: h.city.country_code().to_string(),
            orb_deg: h.orb_deg,
            distance_km: h.distance_km,
            population: h.city.population(),
        })
        .collect();

    serde_json::to_string_pretty(&items).unwrap_or_default()
}

fn format_acg_md<C: CityRecord>(hits: &[&CityHit<C>]) -> String {
    let mut s = String::new();
    s.push_str("| City | State | Country | Orb (°) | Dist (km) | Pop |\n");
    s.push_str("|---|---|---|---|---|---|\n");
    for hit in hits {
        s.push_str(&format!(
            "| {} | {} | {} | {:.4} | {:.0} | {} |\n",
            hit.city.name(),
            hit.city.admin1_code(),
            hit.city.country_code(),
            hit.orb_deg,
            hit.distance_km,
            hit.city.population()
        ));
    }
    s
}

pub fn export_acg_parans(
    parans: &[crate::acg::AcgParan],
    format: ExportFormat,
    path: PathBuf,
    limit: Option<usize>,
) -> std::io::Result<()> {
    let limit = limit.unwrap_or(parans.len());
    let data: Vec<&crate::acg::AcgParan> = parans.iter().take(limit).collect();
    let content = match format {
        ExportFormat::Txt => format_acg_parans_txt(&data),
        ExportFormat::Csv => format_acg_parans_csv(&data),
        ExportFormat::Json => serde_json::to_string_pretty(&data).unwrap_or_default(),
        ExportFormat::Markdown => format_acg_parans_md(&data),
    };
    fs::write(path, content)
}

fn format_acg_parans_txt(parans: &[&crate::acg::AcgParan]) -> String {
    let mut s = String::new();
    s.push_str(&format!(
        "{:<18} {:<18} {:>9} {:>10} {:<24} {:>8}  {}\n",
        "Line A", "Line B", "Lat", "Lon", "Nearest City", "Dist(km)", "Latitude Band"
    ));
    s.push_str(&"-".repeat(110));
    s.push('\n');
    for p in parans {
        let la = format!("{} {}", p.planet_a, p.angle_a);
        let lb = format!("{} {}", p.planet_b, p.angle_b);
        let city = if p.nearest_country.is_empty() {
            p.nearest_city.clone()
        } else {
            format!("{}, {}", p.nearest_city, p.nearest_country)
        };
        s.push_str(&format!(
            "{:<18} {:<18} {:>8.3}° {:>9.3}° {:<24} {:>8.0}  {}\n",
            la,
            lb,
            p.lat,
            p.lon,
            city,
            p.distance_km,
            p.major_cities.join("; ")
        ));
    }
    s
}

fn format_acg_parans_csv(parans: &[&crate::acg::AcgParan]) -> String {
    let mut s = String::new();
    s.push_str(
        "PlanetA,AngleA,PlanetB,AngleB,Lat,Lon,NearestCity,Country,DistanceKm,MajorCities,KbSlug\n",
    );
    for p in parans {
        s.push_str(&format!(
            "\"{}\",\"{}\",\"{}\",\"{}\",{:.5},{:.5},\"{}\",\"{}\",{:.1},\"{}\",\"{}\"\n",
            p.planet_a,
            p.angle_a,
            p.planet_b,
            p.angle_b,
            p.lat,
            p.lon,
            p.nearest_city,
            p.nearest_country,
            p.distance_km,
            p.major_cities.join("; "),
            p.kb_slug
        ));
    }
    s
}

fn format_acg_parans_md(parans: &[&crate::acg::AcgParan]) -> String {
    let mut s = String::new();
    s.push_str("| Line A | Line B | Lat | Lon | Nearest City | Dist (km) | Latitude Band | KB |\n");
    s.push_str("|---|---|---:|---:|---|---:|---|---|\n");
    for p in parans {
        s.push_str(&format!(
            "| {} {} | {} {} | {:.2}° | {:.2}° | {}, {} | {:.0} | {} | `{}` |\n",
            p.planet_a,
            p.angle_a,
            p.planet_b,
            p.angle_b,
            p.lat,
            p.lon,
            p.nearest_city,
            p.nearest_country,
            p.distance_km,
            p.major_cities.join(", "),
            p.kb_slug
        ));
    }
    s
}

// ─────────────────────────────────────────────────────────────────────────────
// Unified Multi-Format Document Exporter (CLI, Intent Bus, GUI, Drive, LAN)
// ─────────────────────────────────────────────────────────────────────────────

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DocumentExportFormat {
    Txt,
    Csv,
    Json,
    Markdown,
    Html,
    Pcalc,
    ParabolaBundle,
}

impl DocumentExportFormat {
    pub fn extension(&self) -> &'static str {
        match self {
            DocumentExportFormat::Txt => "txt",
            DocumentExportFormat::Csv => "csv",
            DocumentExportFormat::Json => "json",
            DocumentExportFormat::Markdown => "md",
            DocumentExportFormat::Html => "html",
            DocumentExportFormat::Pcalc => "pcalc.json",
            DocumentExportFormat::ParabolaBundle => "parabola",
        }
    }

    pub fn mime_type(&self) -> &'static str {
        match self {
            DocumentExportFormat::Txt => "text/plain; charset=utf-8",
            DocumentExportFormat::Csv => "text/csv; charset=utf-8",
            DocumentExportFormat::Json | DocumentExportFormat::Pcalc => {
                "application/json; charset=utf-8"
            }
            DocumentExportFormat::Markdown => "text/markdown; charset=utf-8",
            DocumentExportFormat::Html => "text/html; charset=utf-8",
            DocumentExportFormat::ParabolaBundle => "application/vnd.parabola.bundle+json",
        }
    }

    pub fn from_str_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "txt" | "text" | "plain" => Ok(Self::Txt),
            "csv" => Ok(Self::Csv),
            "json" => Ok(Self::Json),
            "md" | "markdown" => Ok(Self::Markdown),
            "html" | "htm" => Ok(Self::Html),
            "pcalc" | "pcalc.json" => Ok(Self::Pcalc),
            "parabola" | "bundle" | "parabola-bundle" => Ok(Self::ParabolaBundle),
            other => Err(format!(
                "Unsupported export format '{other}'. Supported: txt, csv, json, md, html, pcalc, parabola"
            )),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportedDocumentPayload {
    pub artifact_kind: String,
    pub format: String,
    pub filename: String,
    pub mime_type: String,
    pub size_bytes: usize,
    pub blake3_hash8: String,
    pub content_base64: String,
    pub text_preview: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub written_path: Option<String>,
}

fn html_escape(raw: &str) -> String {
    raw.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

fn csv_esc(raw: &str) -> String {
    if raw.contains(',') || raw.contains('"') || raw.contains('\n') {
        format!("\"{}\"", raw.replace('"', "\"\""))
    } else {
        raw.to_string()
    }
}

fn clean_doc_title<'a>(title: &'a str, fallback: &'a str) -> &'a str {
    let trimmed = title.trim();
    if trimmed.is_empty() {
        fallback
    } else {
        trimmed
    }
}

fn fmt_dms<D: Into<u32>>(deg: D, min: D, sec: D) -> String {
    format!("{:02}°{:02}'{:02}\"", deg.into(), min.into(), sec.into())
}

fn write_csv_row(out: &mut String, cols: &[&str]) {
    for (i, c) in cols.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push_str(&csv_esc(c));
    }
    out.push('\n');
}

fn write_md_table(out: &mut String, headers: &[&str], rows: impl IntoIterator<Item = Vec<String>>) {
    out.push('|');
    for h in headers {
        out.push_str(&format!(" {h} |"));
    }
    out.push_str("\n|");
    for _ in headers {
        out.push_str("---|");
    }
    out.push('\n');
    for row in rows {
        out.push('|');
        for cell in row {
            out.push_str(&format!(" {cell} |"));
        }
        out.push('\n');
    }
}

fn html_table(headers: &[&str], rows: impl IntoIterator<Item = Vec<String>>) -> String {
    let mut out = String::from("<table><thead><tr>");
    for h in headers {
        out.push_str(&format!("<th>{}</th>", html_escape(h)));
    }
    out.push_str("</tr></thead><tbody>");
    for row in rows {
        out.push_str("<tr>");
        for cell in row {
            out.push_str(&format!("<td>{}</td>", html_escape(&cell)));
        }
        out.push_str("</tr>");
    }
    out.push_str("</tbody></table>");
    out
}

fn wrap_html_report(title: &str, subtitle: &str, body_html: &str) -> String {
    format!(
        "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n<title>{t}</title>\n<style>\nbody{{font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;max-width:980px;margin:28px auto;padding:0 18px;color:#111827;background:#fafafa;line-height:1.5;}}\nh1{{font-size:24px;margin-bottom:4px;}} .sub{{color:#4b5563;font-size:13px;margin-bottom:20px;}}\nh2{{font-size:16px;margin-top:24px;border-bottom:1px solid #e5e7eb;padding-bottom:6px;}}\ntable{{width:100%;border-collapse:collapse;margin:10px 0 18px;background:#fff;border:1px solid #e5e7eb;font-size:13px;}}\nth,td{{padding:7px 10px;border-bottom:1px solid #e5e7eb;text-align:left;}} th{{background:#f3f4f6;font-weight:700;}}\npre{{background:#111827;color:#e5e7eb;padding:12px;border-radius:8px;overflow:auto;font-size:12px;}}\n.foot{{margin-top:28px;color:#6b7280;font-size:11px;}}\n@page{{margin:15mm;}}\n@media print{{body{{max-width:none;margin:0;padding:0;background:#fff;}} pre{{background:none;color:#000;border:1px solid #999;white-space:pre-wrap;}} thead{{display:table-header-group;}} tr,h2{{break-inside:avoid;}} h2{{break-after:avoid;}}}}\n</style>\n</head>\n<body>\n<h1>{t}</h1>\n<div class=\"sub\">{sub}</div>\n{body}\n<div class=\"foot\">Generated by PARABOLA • Built on Laminar One, by PARABOLA Engineering</div>\n</body>\n</html>\n",
        t = html_escape(title),
        sub = html_escape(subtitle),
        body = body_html
    )
}

fn finalize_payload(
    artifact_kind: &str,
    title: &str,
    fallback_stem: &str,
    format: DocumentExportFormat,
    bytes: Vec<u8>,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let b3 = blake3::hash(&bytes).to_hex().to_string();
    let hash8 = b3[..8].to_string();
    let stem = crate::cases::slugify_filename(title, fallback_stem);
    let filename = format!("{stem}.{}", format.extension());
    let written_path = if let Some(out) = output_path.map(str::trim).filter(|s| !s.is_empty()) {
        let p = PathBuf::from(out);
        if let Some(parent) = p.parent()
            && !parent.as_os_str().is_empty()
        {
            fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        fs::write(&p, &bytes)
            .map_err(|e| format!("Failed writing export '{}': {e}", p.display()))?;
        Some(p.to_string_lossy().to_string())
    } else {
        None
    };

    let preview_full = String::from_utf8_lossy(&bytes);
    let text_preview = preview_full.chars().take(12_000).collect();

    Ok(ExportedDocumentPayload {
        artifact_kind: artifact_kind.to_string(),
        format: format.extension().to_string(),
        filename,
        mime_type: format.mime_type().to_string(),
        size_bytes: bytes.len(),
        blake3_hash8: hash8,
        content_base64: crate::codec::encode_base64_standard(&bytes),
        text_preview,
        written_path,
    })
}

pub fn export_chart_analysis_document(
    title: &str,
    analysis: &crate::analysis::FullChartAnalysis,
    parts_opt: Option<&crate::arabic_parts::ArabicPartsResult>,
    stars_opt: Option<&crate::fixed_stars::FixedStarsResult>,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let clean_title = clean_doc_title(title, "PARABOLA Chart");
    let bytes = match format {
        DocumentExportFormat::Json => serde_json::to_vec_pretty(&serde_json::json!({
            "title": clean_title,
            "analysis": analysis,
            "arabicParts": parts_opt,
            "fixedStars": stars_opt,
        }))
        .map_err(|e| e.to_string())?,
        DocumentExportFormat::Csv => {
            let mut s = String::from(
                "Section,Name,LongitudeDeg,Sign,Position,House,SpeedDegDay,Dignity,Extra\n",
            );
            if let Some(ref vm) = analysis.varga_meta {
                write_csv_row(
                    &mut s,
                    &[
                        "Varga",
                        &format!("{} ({})", vm.code, vm.sanskrit_name),
                        &format!("{:.6}", vm.base_asc_lon),
                        "",
                        &vm.english_name,
                        "",
                        "",
                        &vm.domain,
                        &format!("Divisor={}", vm.divisor),
                    ],
                );
            }
            s.push_str(&format!("Angle,Ascendant,{:.6},,,,0,,\n", analysis.asc));
            s.push_str(&format!("Angle,MC,{:.6},,,,0,,\n", analysis.mc));
            for p in &analysis.planets {
                write_csv_row(
                    &mut s,
                    &[
                        "Planet",
                        &p.name,
                        &format!("{:.6}", p.lon),
                        &p.sign_name,
                        &fmt_dms(p.deg, p.min, p.sec),
                        &p.house.to_string(),
                        &format!("{:.5}", p.speed_lon),
                        p.dignity.as_deref().unwrap_or(""),
                        if p.is_retrograde {
                            "Retrograde"
                        } else {
                            "Direct"
                        },
                    ],
                );
            }
            for a in &analysis.aspects {
                write_csv_row(
                    &mut s,
                    &[
                        "Aspect",
                        &format!("{} - {}", a.body_a, a.body_b),
                        &format!("{:.2}", a.exact_angle),
                        &a.aspect_name,
                        "",
                        "",
                        "",
                        &format!("{:.3}", a.orb_deg),
                        if a.is_applying {
                            "Applying"
                        } else {
                            "Separating"
                        },
                    ],
                );
            }
            if let Some(pr) = parts_opt {
                for pt in &pr.parts {
                    write_csv_row(
                        &mut s,
                        &[
                            "ArabicPart",
                            &pt.name,
                            &format!("{:.6}", pt.lon),
                            &pt.sign_name,
                            &fmt_dms(pt.deg, pt.min, pt.sec),
                            &pt.house.to_string(),
                            "",
                            "",
                            &pt.formula_summary,
                        ],
                    );
                }
            }
            if let Some(sr) = stars_opt {
                for st in &sr.stars {
                    write_csv_row(
                        &mut s,
                        &[
                            "FixedStar",
                            &st.name,
                            &format!("{:.6}", st.lon),
                            &st.sign_name,
                            &fmt_dms(st.deg, st.min, st.sec),
                            &st.house.to_string(),
                            "",
                            "",
                            &format!("mag {:.2}", st.mag),
                        ],
                    );
                }
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let varga_line = analysis
                .varga_meta
                .as_ref()
                .filter(|vm| vm.code != "D1")
                .map(|vm| {
                    format!(
                        "\n- **Varga Division:** `{}` (**{}** — *{}* | *{}* • Base D1 Lagna `{:.2}°`)",
                        vm.code, vm.sanskrit_name, vm.english_name, vm.domain, vm.base_asc_lon
                    )
                })
                .unwrap_or_default();
            let mut s = format!(
                "# {clean_title}\n\n- **UTC:** `{}` (JD `{:.5}`)\n- **Coordinates:** `{:.4}, {:.4}` • **Houses:** `{}` • **Zodiac:** `{}`\n- **Sect:** {} • **Ephemeris:** {}{varga_line}\n\n## Planets\n\n",
                analysis.utc_datetime,
                analysis.jd_ut,
                analysis.lat,
                analysis.lon,
                analysis.hsys,
                analysis.zodiac_mode,
                if analysis.is_day_chart {
                    "Day"
                } else {
                    "Night"
                },
                analysis.ephemeris_source,
            );
            write_md_table(
                &mut s,
                &[
                    "Body", "Sign", "Position", "Lon (°)", "House", "Speed", "Dignity",
                ],
                analysis.planets.iter().map(|p| {
                    vec![
                        format!("{}{}", p.name, if p.is_retrograde { " (Rx)" } else { "" }),
                        p.sign_name.clone(),
                        fmt_dms(p.deg, p.min, p.sec),
                        format!("{:.4}°", p.lon),
                        p.house.to_string(),
                        format!("{:.4}°/d", p.speed_lon),
                        p.dignity.as_deref().unwrap_or("-").to_string(),
                    ]
                }),
            );
            s.push_str("\n## Aspects\n\n");
            write_md_table(
                &mut s,
                &["Body A", "Aspect", "Body B", "Orb", "Applying"],
                analysis.aspects.iter().map(|a| {
                    vec![
                        a.body_a.clone(),
                        a.aspect_name.clone(),
                        a.body_b.clone(),
                        format!("{:.2}°", a.orb_deg),
                        if a.is_applying { "Yes" } else { "No" }.to_string(),
                    ]
                }),
            );
            if let Some(ref ds) = analysis.dasha_summary {
                s.push_str(&format!(
                    "\n## Vimshottari Dasha ({})\n\n- **Janma Nakshatra:** {} Pada {} (Lord: {})\n- **Birth Balance:** {}\n- **Active Stack:** {}\n\n",
                    ds.ayanamsa_name,
                    ds.nakshatra_name,
                    ds.nakshatra_pada,
                    ds.nakshatra_lord,
                    ds.birth_balance_display,
                    ds.active.summary_line,
                ));
                write_md_table(
                    &mut s,
                    &[
                        "Lord",
                        "Sanskrit",
                        "Start (UTC)",
                        "End (UTC)",
                        "Years",
                        "Notes",
                    ],
                    ds.mahadashas.iter().map(|md| {
                        let notes = match (md.is_active, md.is_birth_balance) {
                            (true, true) => "ACTIVE (Balance)",
                            (true, false) => "ACTIVE",
                            (false, true) => "Balance",
                            (false, false) => "",
                        };
                        vec![
                            md.lord.clone(),
                            md.lord_sanskrit.clone(),
                            md.start_utc.clone(),
                            md.end_utc.clone(),
                            format!("{:.2}", md.duration_years),
                            notes.to_string(),
                        ]
                    }),
                );
            }
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let varga_txt = analysis
                .varga_meta
                .as_ref()
                .filter(|vm| vm.code != "D1")
                .map(|vm| {
                    format!(
                        "\nVarga: {} ({} - {} / {})",
                        vm.code, vm.sanskrit_name, vm.english_name, vm.domain
                    )
                })
                .unwrap_or_default();
            let mut s = format!(
                "=== {clean_title} ===\nUTC: {} (JD {:.5})\nLat/Lon: {:.4}, {:.4} | Houses: {} | Zodiac: {}{varga_txt}\n\nPLANETS\n",
                analysis.utc_datetime,
                analysis.jd_ut,
                analysis.lat,
                analysis.lon,
                analysis.hsys,
                analysis.zodiac_mode
            );
            for p in &analysis.planets {
                s.push_str(&format!(
                    "{:<16} {:<11} {:02}°{:02}'{:02}\" (H{:02}) spd={:+.4}{} {}\n",
                    p.name,
                    p.sign_name,
                    p.deg,
                    p.min,
                    p.sec,
                    p.house,
                    p.speed_lon,
                    if p.is_retrograde { " Rx" } else { "" },
                    p.dignity.as_deref().unwrap_or("")
                ));
            }
            s.push_str("\nASPECTS\n");
            for a in &analysis.aspects {
                s.push_str(&format!(
                    "{:<12} {:<12} {:<12} orb={:.2}°\n",
                    a.body_a, a.aspect_name, a.body_b, a.orb_deg
                ));
            }
            if let Some(ref ds) = analysis.dasha_summary {
                s.push_str(&format!(
                    "\nVIMSHOTTARI DASHA ({})\nJanma Nakshatra: {} Pada {} ({}) | Balance: {}\nActive: {}\n",
                    ds.ayanamsa_name,
                    ds.nakshatra_name,
                    ds.nakshatra_pada,
                    ds.nakshatra_lord,
                    ds.birth_balance_display,
                    ds.active.summary_line,
                ));
                for md in &ds.mahadashas {
                    s.push_str(&format!(
                        "{:<9} {} -> {} ({:.2}y){}\n",
                        md.lord,
                        md.start_utc,
                        md.end_utc,
                        md.duration_years,
                        if md.is_active { " [ACTIVE]" } else { "" }
                    ));
                }
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let varga_banner = analysis
                .varga_meta
                .as_ref()
                .filter(|vm| vm.code != "D1")
                .map(|vm| {
                    format!(
                        "<p><strong>Varga Division:</strong> {} ({} — {} • {})</p>",
                        html_escape(&vm.code),
                        html_escape(&vm.sanskrit_name),
                        html_escape(&vm.english_name),
                        html_escape(&vm.domain)
                    )
                })
                .unwrap_or_default();
            let mut body = format!(
                "{varga_banner}<h2>Planetary Placements</h2><table><thead><tr><th>Body</th><th>Sign</th><th>Position</th><th>House</th><th>Speed</th><th>Dignity</th></tr></thead><tbody>"
            );
            for p in &analysis.planets {
                body.push_str(&format!(
                    "<tr><td>{}{}</td><td>{}</td><td>{:02}°{:02}'{:02}\"</td><td>{}</td><td>{:.4}°/d</td><td>{}</td></tr>",
                    html_escape(&p.name),
                    if p.is_retrograde { " (Rx)" } else { "" },
                    html_escape(&p.sign_name),
                    p.deg,
                    p.min,
                    p.sec,
                    p.house,
                    p.speed_lon,
                    html_escape(p.dignity.as_deref().unwrap_or("-"))
                ));
            }
            body.push_str("</tbody></table><h2>Aspects</h2><table><thead><tr><th>Body A</th><th>Aspect</th><th>Body B</th><th>Orb</th><th>State</th></tr></thead><tbody>");
            for a in &analysis.aspects {
                body.push_str(&format!(
                    "<tr><td>{}</td><td>{}</td><td>{}</td><td>{:.2}°</td><td>{}</td></tr>",
                    html_escape(&a.body_a),
                    html_escape(&a.aspect_name),
                    html_escape(&a.body_b),
                    a.orb_deg,
                    if a.is_applying {
                        "Applying"
                    } else {
                        "Separating"
                    }
                ));
            }
            body.push_str("</tbody></table>");
            if let Some(ref ds) = analysis.dasha_summary {
                body.push_str(&format!(
                    "<h2>Vimshottari Dasha ({})</h2><p><strong>Janma Nakshatra:</strong> {} Pada {} ({}) • <strong>Balance:</strong> {} • <strong>Active:</strong> {}</p><table><thead><tr><th>Lord</th><th>Start UTC</th><th>End UTC</th><th>Years</th><th>State</th></tr></thead><tbody>",
                    html_escape(&ds.ayanamsa_name),
                    html_escape(&ds.nakshatra_name),
                    ds.nakshatra_pada,
                    html_escape(&ds.nakshatra_lord),
                    html_escape(&ds.birth_balance_display),
                    html_escape(&ds.active.summary_line),
                ));
                for md in &ds.mahadashas {
                    body.push_str(&format!(
                        "<tr><td>{}</td><td>{}</td><td>{}</td><td>{:.2}</td><td>{}</td></tr>",
                        html_escape(&md.lord),
                        html_escape(&md.start_utc),
                        html_escape(&md.end_utc),
                        md.duration_years,
                        if md.is_active { "Active" } else { "-" }
                    ));
                }
                body.push_str("</tbody></table>");
            }
            let sub = format!(
                "{} • {:.4}, {:.4} • {} • {}",
                analysis.utc_datetime,
                analysis.lat,
                analysis.lon,
                analysis.zodiac_mode,
                analysis.ephemeris_source
            );
            wrap_html_report(clean_title, &sub, &body).into_bytes()
        }
        _ => {
            return Err(format!(
                "Format '{}' is not valid for a chart report",
                format.extension()
            ));
        }
    };
    finalize_payload(
        "chart",
        clean_title,
        "parabola_chart",
        format,
        bytes,
        output_path,
    )
}

pub fn export_zr_document(
    title: &str,
    lot_name: &str,
    l1: &[ZRPeriod],
    l2: &[ZRPeriod],
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let clean_title = clean_doc_title(title, "Zodiacal Releasing");
    let combined: Vec<&ZRPeriod> = l1.iter().chain(l2.iter()).collect();
    let bytes = match format {
        DocumentExportFormat::Json => serde_json::to_vec_pretty(&serde_json::json!({
            "title": clean_title,
            "lotName": lot_name,
            "l1": l1,
            "l2": l2,
        }))
        .map_err(|e| e.to_string())?,
        DocumentExportFormat::Csv => {
            let mut s = String::from("Level,Sign,Ruler,StartUTC,EndUTC,LB\n");
            for p in &combined {
                s.push_str(&format!(
                    "L{},{:?},{:?},{},{},{}\n",
                    p.level,
                    p.sign,
                    p.ruler,
                    p.start.format("%Y-%m-%d %H:%M"),
                    p.end.format("%Y-%m-%d %H:%M"),
                    p.is_lob
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!(
                "# {clean_title} (Lot of {lot_name})\n\n| Level | Sign | Ruler | Start (UTC) | End (UTC) | Notes |\n|---|---|---|---|---|---|\n"
            );
            for p in &combined {
                s.push_str(&format!(
                    "| L{} | {:?} | {:?} | {} | {} | {} |\n",
                    p.level,
                    p.sign,
                    p.ruler,
                    p.start.format("%Y-%m-%d %H:%M"),
                    p.end.format("%Y-%m-%d %H:%M"),
                    if p.is_lob { "LB" } else { "" }
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!("=== {clean_title} (Lot of {lot_name}) ===\n");
            for p in &combined {
                s.push_str(&format!(
                    "L{} {:<12} ({:?})  {} -> {}{}\n",
                    p.level,
                    format!("{:?}", p.sign),
                    p.ruler,
                    p.start.format("%Y-%m-%d %H:%M"),
                    p.end.format("%Y-%m-%d %H:%M"),
                    if p.is_lob { " [LB]" } else { "" }
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let body = html_table(
                &[
                    "Level",
                    "Sign",
                    "Ruler",
                    "Start (UTC)",
                    "End (UTC)",
                    "Notes",
                ],
                combined.iter().map(|p| {
                    vec![
                        format!("L{}", p.level),
                        format!("{:?}", p.sign),
                        format!("{:?}", p.ruler),
                        p.start.format("%Y-%m-%d %H:%M").to_string(),
                        p.end.format("%Y-%m-%d %H:%M").to_string(),
                        if p.is_lob { "Loosing of the Bond" } else { "" }.to_string(),
                    ]
                }),
            );
            wrap_html_report(
                clean_title,
                &format!("Zodiacal Releasing from Lot of {lot_name}"),
                &body,
            )
            .into_bytes()
        }
        _ => {
            return Err(format!(
                "Unsupported format '{}' for ZR export",
                format.extension()
            ));
        }
    };
    finalize_payload("zr", clean_title, "parabola_zr", format, bytes, output_path)
}

pub fn export_acg_document(
    title: &str,
    map_data: &crate::analysis::AcgMapData,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let clean_title = clean_doc_title(title, "AstroCartoGraphy Report");
    let bytes = match format {
        DocumentExportFormat::Json => {
            serde_json::to_vec_pretty(map_data).map_err(|e| e.to_string())?
        }
        DocumentExportFormat::Csv => {
            let mut s =
                String::from("Planet,Angle,City,Country,Lat,Lon,OrbDeg,DistanceKm,Population\n");
            for c in &map_data.cities {
                s.push_str(&format!(
                    "{},{},{},{},{:.4},{:.4},{:.3},{:.1},{}\n",
                    csv_esc(&c.planet),
                    csv_esc(&c.angle),
                    csv_esc(&c.city),
                    csv_esc(&c.country),
                    c.lat,
                    c.lon,
                    c.orb_deg,
                    c.distance_km,
                    c.population
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!(
                "# {clean_title}\n\nJD UT: `{:.5}` • Max Orb: `{:.1}°`\n\n## Cities Under Planetary Lines\n\n| Planet | Angle | City | Country | Orb (°) | Dist (km) |\n|---|---|---|---|---:|---:|\n",
                map_data.jd_ut, map_data.max_orb_deg
            );
            for c in &map_data.cities {
                s.push_str(&format!(
                    "| {} | {} | {} | {} | {:.2}° | {:.0} |\n",
                    c.planet, c.angle, c.city, c.country, c.orb_deg, c.distance_km
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!("=== {clean_title} (JD {:.5}) ===\n", map_data.jd_ut);
            for c in &map_data.cities {
                s.push_str(&format!(
                    "{:<10} {:<4} {:<24} ({}) orb={:.2}° dist={:.0}km\n",
                    c.planet, c.angle, c.city, c.country, c.orb_deg, c.distance_km
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let body = format!(
                "<h2>Planetary Line Crossings & Cities</h2>{}",
                html_table(
                    &["Planet", "Angle", "City", "Country", "Orb", "Distance"],
                    map_data.cities.iter().map(|c| vec![
                        c.planet.clone(),
                        c.angle.clone(),
                        c.city.clone(),
                        c.country.clone(),
                        format!("{:.2}°", c.orb_deg),
                        format!("{:.0} km", c.distance_km),
                    ]),
                )
            );
            wrap_html_report(clean_title, &format!("JD UT {:.5}", map_data.jd_ut), &body)
                .into_bytes()
        }
        _ => {
            return Err(format!(
                "Unsupported format '{}' for ACG export",
                format.extension()
            ));
        }
    };
    finalize_payload(
        "acg",
        clean_title,
        "parabola_acg",
        format,
        bytes,
        output_path,
    )
}

pub fn export_ephemeris_document(
    title: &str,
    ephem: &crate::sparse::YearEphemerisBreakdown,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let default_title = format!("Year Ephemeris {}", ephem.year);
    let clean_title = clean_doc_title(title, &default_title);
    let bytes = match format {
        DocumentExportFormat::Json => {
            serde_json::to_vec_pretty(ephem).map_err(|e| e.to_string())?
        }
        DocumentExportFormat::Csv => {
            let mut s = String::from("Month,UTCDate,JdUT,Category,Body,Sign,Title,Detail\n");
            for m in &ephem.months {
                for ev in &m.events {
                    s.push_str(&format!(
                        "{},{},{:.5},{},{},{},{},{}\n",
                        m.month,
                        csv_esc(&ev.utc_date),
                        ev.jd_ut,
                        csv_esc(&ev.category),
                        csv_esc(&ev.body),
                        csv_esc(&ev.sign_name),
                        csv_esc(&ev.title),
                        csv_esc(&ev.detail)
                    ));
                }
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!("# {clean_title} ({})\n\n", ephem.zodiac_mode);
            for m in &ephem.months {
                s.push_str(&format!("## {}\n\n", m.month_name));
                for ev in &m.events {
                    s.push_str(&format!(
                        "- `{}` **{}** — {}\n",
                        ev.utc_date, ev.title, ev.detail
                    ));
                }
                s.push('\n');
            }
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!("=== {clean_title} ===\n");
            for m in &ephem.months {
                s.push_str(&format!("\n-- {} --\n", m.month_name));
                for ev in &m.events {
                    s.push_str(&format!("{} | {} | {}\n", ev.utc_date, ev.title, ev.detail));
                }
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let body = html_table(
                &["Date", "Category", "Event", "Detail"],
                ephem.months.iter().flat_map(|m| m.events.iter()).map(|ev| {
                    vec![
                        ev.utc_date.clone(),
                        ev.category.clone(),
                        ev.title.clone(),
                        ev.detail.clone(),
                    ]
                }),
            );
            wrap_html_report(clean_title, &ephem.zodiac_mode, &body).into_bytes()
        }
        _ => {
            return Err(format!(
                "Unsupported format '{}' for ephemeris export",
                format.extension()
            ));
        }
    };
    finalize_payload(
        "ephemeris",
        clean_title,
        "parabola_ephemeris",
        format,
        bytes,
        output_path,
    )
}

pub fn export_calculation_document(
    rec: &crate::cases::SavedCalculationRecord,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    if rec.is_locked {
        return Err(format!(
            "Calculation '{}' is locked; unlock before exporting",
            rec.title
        ));
    }
    let exec_res = crate::script_model::ScriptExecutionResult {
        format: rec.format.clone(),
        language_version: rec.language_version.clone(),
        title: rec.title.clone(),
        script_source: rec.script_source.clone(),
        executed_utc: rec.updated_utc.clone(),
        duration_ms: rec.duration_ms,
        steps_evaluated: rec.steps_evaluated,
        hit_count: rec.hit_count,
        summary: rec.summary.clone(),
        config: rec.config.clone(),
        charts: rec.charts.clone(),
        sections: rec.sections.clone(),
        warnings: rec.warnings.clone(),
    };
    let bytes = match format {
        DocumentExportFormat::Pcalc | DocumentExportFormat::Json => {
            serde_json::to_vec_pretty(rec).map_err(|e| e.to_string())?
        }
        DocumentExportFormat::Csv => {
            crate::script_model::script_result_to_csv(&exec_res).into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!(
                "# {}\n\n- **Summary:** {}\n- **Executed:** `{}` (`{} ms`, `{}` steps)\n\n```powerglove\n{}\n```\n\n",
                rec.title,
                rec.summary,
                rec.updated_utc,
                rec.duration_ms,
                rec.steps_evaluated,
                rec.script_source
            );
            for sec in &rec.sections {
                s.push_str(&format!("## {}\n\n", sec.heading));
                for r in &sec.rows {
                    let cells_str = r
                        .cells
                        .iter()
                        .map(|(k, v)| format!("{k}={v}"))
                        .collect::<Vec<_>>()
                        .join(", ");
                    s.push_str(&format!(
                        "- **{}** {}{}{}\n",
                        r.peak_utc.as_deref().or(r.label.as_deref()).unwrap_or("-"),
                        r.tightest_orb_deg
                            .map(|o| format!("(orb {o:.3}°) "))
                            .unwrap_or_default(),
                        if cells_str.is_empty() { "" } else { "— " },
                        cells_str
                    ));
                }
                s.push('\n');
            }
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!("=== {} ===\n{}\n\n", rec.title, rec.summary);
            for sec in &rec.sections {
                s.push_str(&format!("-- {} --\n", sec.heading));
                for r in &sec.rows {
                    s.push_str(&format!(
                        "{} | {}\n",
                        r.peak_utc.as_deref().or(r.label.as_deref()).unwrap_or("-"),
                        r.cells
                            .iter()
                            .map(|(k, v)| format!("{k}={v}"))
                            .collect::<Vec<_>>()
                            .join(", ")
                    ));
                }
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let mut body = format!(
                "<p><strong>Summary:</strong> {}</p><h2>PARABOLA PowerGlove</h2><pre>{}</pre>",
                html_escape(&rec.summary),
                html_escape(&rec.script_source)
            );
            for sec in &rec.sections {
                body.push_str(&format!("<h2>{}</h2><table><thead><tr><th>Peak / Label</th><th>Window</th><th>Orb</th><th>Values</th></tr></thead><tbody>", html_escape(&sec.heading)));
                for r in &sec.rows {
                    let vals = r
                        .cells
                        .iter()
                        .map(|(k, v)| format!("{k}: {v}"))
                        .collect::<Vec<_>>()
                        .join(" • ");
                    let win = match (r.start_utc.as_deref(), r.end_utc.as_deref()) {
                        (Some(a), Some(b)) => format!("{a} → {b}"),
                        _ => String::new(),
                    };
                    body.push_str(&format!(
                        "<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>",
                        html_escape(r.peak_utc.as_deref().or(r.label.as_deref()).unwrap_or("-")),
                        html_escape(&win),
                        r.tightest_orb_deg
                            .map(|o| format!("{o:.3}°"))
                            .unwrap_or_default(),
                        html_escape(&vals)
                    ));
                }
                body.push_str("</tbody></table>");
            }
            wrap_html_report(
                &rec.title,
                &format!(
                    "PARABOLA PowerGlove {} • {}",
                    rec.language_version, rec.updated_utc
                ),
                &body,
            )
            .into_bytes()
        }
        DocumentExportFormat::ParabolaBundle => {
            return Err("Use export_case_document() to export a .parabola bundle".to_string());
        }
    };
    finalize_payload(
        "calculation",
        &rec.title,
        "parabola_calc",
        format,
        bytes,
        output_path,
    )
}

pub fn export_case_document(
    case_rec: &crate::cases::InvestigationCase,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    if case_rec.is_locked {
        return Err(format!(
            "Case '{}' is locked; unlock before exporting",
            case_rec.title
        ));
    }
    let bytes = match format {
        DocumentExportFormat::Json => {
            serde_json::to_vec_pretty(case_rec).map_err(|e| e.to_string())?
        }
        DocumentExportFormat::ParabolaBundle => {
            let tmp = std::env::temp_dir().join(format!(
                "parabola_bundle_{}.parabola",
                crate::cases::slugify_filename(&case_rec.id, "case")
            ));
            let (_, _, _) = crate::share::export_share_bundle_file(
                Some(&case_rec.id),
                None,
                None,
                true,
                true,
                &tmp.to_string_lossy(),
            )?;
            let raw = fs::read(&tmp).map_err(|e| e.to_string())?;
            let _ = fs::remove_file(&tmp);
            raw
        }
        DocumentExportFormat::Csv => {
            let mut s = String::from("ItemKind,ID,TitleOrLabel,Detail,UpdatedOrDate\n");
            for ch in &case_rec.charts {
                s.push_str(&format!(
                    "Chart,{},{},\"{} {}\",{}\n",
                    csv_esc(&ch.id),
                    csv_esc(&ch.label),
                    csv_esc(&ch.role),
                    csv_esc(ch.location_name.as_deref().unwrap_or("")),
                    csv_esc(&ch.date_display)
                ));
            }
            for n in &case_rec.notes {
                s.push_str(&format!(
                    "Note,{},{},{},{}\n",
                    csv_esc(&n.id),
                    csv_esc(&n.title),
                    csv_esc(&n.content),
                    csv_esc(&n.updated_utc)
                ));
            }
            for c in &case_rec.calculations {
                s.push_str(&format!(
                    "Calculation,{},{},{},{}\n",
                    csv_esc(&c.id),
                    csv_esc(&c.title),
                    csv_esc(&c.summary),
                    csv_esc(&c.updated_utc)
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!(
                "# {}\n\n- Category: `{}`\n- Charts: {} | Notes: {} | ZR Pages: {} | Calculations: {}\n\n",
                case_rec.title,
                case_rec.category,
                case_rec.charts.len(),
                case_rec.notes.len(),
                case_rec.zr_pages.len(),
                case_rec.calculations.len()
            );
            for ch in &case_rec.charts {
                s.push_str(&format!(
                    "- **{}** ({}) — {} {}\n",
                    ch.label,
                    ch.role,
                    ch.date_display,
                    ch.location_name.as_deref().unwrap_or("")
                ));
            }
            for c in &case_rec.calculations {
                s.push_str(&format!(
                    "- **Calculation `{}`** (`.pcalc.json`): {}\n",
                    c.title, c.summary
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!(
                "=== CASE: {} ===\nSummary: {}\nCharts: {}, Notes: {}, Calculations: {}\n",
                case_rec.title,
                case_rec.summary,
                case_rec.charts.len(),
                case_rec.notes.len(),
                case_rec.calculations.len()
            );
            for ch in &case_rec.charts {
                s.push_str(&format!(
                    "  * [Chart] {} — {} {}\n",
                    ch.label,
                    ch.date_display,
                    ch.location_name.as_deref().unwrap_or("")
                ));
            }
            for c in &case_rec.calculations {
                s.push_str(&format!("  * [.pcalc.json] {} — {}\n", c.title, c.summary));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let mut body = format!(
                "<p>{}</p><h2>Charts</h2><ul>",
                html_escape(&case_rec.summary)
            );
            for ch in &case_rec.charts {
                body.push_str(&format!(
                    "<li><strong>{}</strong> ({}) — {} {}</li>",
                    html_escape(&ch.label),
                    html_escape(&ch.role),
                    html_escape(&ch.date_display),
                    html_escape(ch.location_name.as_deref().unwrap_or(""))
                ));
            }
            body.push_str("</ul><h2>Custom Calculations (.pcalc.json)</h2><ul>");
            for c in &case_rec.calculations {
                body.push_str(&format!(
                    "<li><strong>{}</strong> — {}</li>",
                    html_escape(&c.title),
                    html_escape(&c.summary)
                ));
            }
            body.push_str("</ul>");
            wrap_html_report(
                &case_rec.title,
                &format!("PARABOLA Investigation Case ({})", case_rec.category),
                &body,
            )
            .into_bytes()
        }
        DocumentExportFormat::Pcalc => {
            return Err("Select a specific calculation item to export as .pcalc.json".to_string());
        }
    };
    finalize_payload(
        "case",
        &case_rec.title,
        "parabola_case",
        format,
        bytes,
        output_path,
    )
}

pub fn export_arabic_parts_document(
    title: &str,
    parts: &crate::arabic_parts::ArabicPartsResult,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let clean_title = clean_doc_title(title, "Arabic Parts");
    let bytes = match format {
        DocumentExportFormat::Json => {
            serde_json::to_vec_pretty(parts).map_err(|e| e.to_string())?
        }
        DocumentExportFormat::Csv => {
            let mut s = String::from("ID,Name,Category,Sign,Degree,House,Formula\n");
            for pt in &parts.parts {
                write_csv_row(
                    &mut s,
                    &[
                        &pt.id,
                        &pt.name,
                        &pt.category,
                        &pt.sign_name,
                        &fmt_dms(pt.deg, pt.min, pt.sec),
                        &pt.house.to_string(),
                        &pt.formula_summary,
                    ],
                );
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!("# {clean_title} ({} parts)\n\n", parts.parts.len());
            write_md_table(
                &mut s,
                &["Name", "Sign", "Position", "House", "Formula"],
                parts.parts.iter().map(|pt| {
                    vec![
                        pt.name.clone(),
                        pt.sign_name.clone(),
                        fmt_dms(pt.deg, pt.min, pt.sec),
                        pt.house.to_string(),
                        format!("`{}`", pt.formula_summary),
                    ]
                }),
            );
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!("=== {clean_title} ===\n");
            for pt in &parts.parts {
                s.push_str(&format!(
                    "{:<28} {:<11} {} (H{:02})  {}\n",
                    pt.name,
                    pt.sign_name,
                    fmt_dms(pt.deg, pt.min, pt.sec),
                    pt.house,
                    pt.formula_summary
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let body = html_table(
                &["Part", "Sign", "Position", "House", "Formula"],
                parts.parts.iter().map(|pt| {
                    vec![
                        pt.name.clone(),
                        pt.sign_name.clone(),
                        fmt_dms(pt.deg, pt.min, pt.sec),
                        pt.house.to_string(),
                        pt.formula_summary.clone(),
                    ]
                }),
            );
            wrap_html_report(
                clean_title,
                &format!("{} Arabic Parts", parts.parts.len()),
                &body,
            )
            .into_bytes()
        }
        _ => {
            return Err(format!(
                "Unsupported format '{}' for Arabic Parts",
                format.extension()
            ));
        }
    };
    finalize_payload(
        "parts",
        clean_title,
        "arabic_parts",
        format,
        bytes,
        output_path,
    )
}

pub fn export_fixed_stars_document(
    title: &str,
    stars: &crate::fixed_stars::FixedStarsResult,
    format: DocumentExportFormat,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let clean_title = clean_doc_title(title, "Fixed Stars");
    let bytes = match format {
        DocumentExportFormat::Json => {
            serde_json::to_vec_pretty(stars).map_err(|e| e.to_string())?
        }
        DocumentExportFormat::Csv => {
            let mut s =
                String::from("ID,Name,Bayer,Constellation,Mag,Sign,Position,House,Nature\n");
            for st in &stars.stars {
                write_csv_row(
                    &mut s,
                    &[
                        &st.id,
                        &st.name,
                        &st.bayer,
                        &st.constellation,
                        &format!("{:.2}", st.mag),
                        &st.sign_name,
                        &fmt_dms(st.deg, st.min, st.sec),
                        &st.house.to_string(),
                        &st.nature,
                    ],
                );
            }
            s.into_bytes()
        }
        DocumentExportFormat::Markdown => {
            let mut s = format!("# {clean_title} ({} stars)\n\n", stars.stars.len());
            write_md_table(
                &mut s,
                &[
                    "Star", "Const", "Mag", "Sign", "Position", "House", "Nature",
                ],
                stars.stars.iter().map(|st| {
                    vec![
                        st.name.clone(),
                        st.constellation.clone(),
                        format!("{:.2}", st.mag),
                        st.sign_name.clone(),
                        fmt_dms(st.deg, st.min, st.sec),
                        st.house.to_string(),
                        st.nature.clone(),
                    ]
                }),
            );
            s.into_bytes()
        }
        DocumentExportFormat::Txt => {
            let mut s = format!("=== {clean_title} ===\n");
            for st in &stars.stars {
                s.push_str(&format!(
                    "{:<18} {:<11} {} (H{:02}) mag={:.2}  {}\n",
                    st.name,
                    st.sign_name,
                    fmt_dms(st.deg, st.min, st.sec),
                    st.house,
                    st.mag,
                    st.nature
                ));
            }
            s.into_bytes()
        }
        DocumentExportFormat::Html => {
            let body = html_table(
                &[
                    "Star",
                    "Constellation",
                    "Mag",
                    "Sign",
                    "Position",
                    "House",
                    "Nature",
                ],
                stars.stars.iter().map(|st| {
                    vec![
                        st.name.clone(),
                        st.constellation.clone(),
                        format!("{:.2}", st.mag),
                        st.sign_name.clone(),
                        fmt_dms(st.deg, st.min, st.sec),
                        st.house.to_string(),
                        st.nature.clone(),
                    ]
                }),
            );
            wrap_html_report(
                clean_title,
                &format!("{} Fixed Stars", stars.stars.len()),
                &body,
            )
            .into_bytes()
        }
        _ => {
            return Err(format!(
                "Unsupported format '{}' for Fixed Stars",
                format.extension()
            ));
        }
    };
    finalize_payload(
        "stars",
        clean_title,
        "fixed_stars",
        format,
        bytes,
        output_path,
    )
}

struct ResolvedChartExportTarget {
    chart_label: Option<String>,
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: String,
    sidereal_ayanamsa: Option<i32>,
    varga_division: Option<String>,
    varga_conventions: Option<crate::vedic::varga::VargaConventions>,
}

fn resolve_chart_export_target_in_dir(
    cases_root: &Path,
    case_id: Option<&str>,
    item_id: Option<&str>,
    jd_ut: Option<f64>,
    lat: Option<f64>,
    lon: Option<f64>,
    hsys: Option<&str>,
    sidereal_ayanamsa: Option<i32>,
) -> Result<ResolvedChartExportTarget, String> {
    if let (Some(cid), Some(chid)) = (case_id, item_id) {
        let c = crate::cases::get_case_in_dir(cases_root, cid).ok_or("Case not found")?;
        let ch = c
            .charts
            .iter()
            .find(|x| x.id == chid)
            .ok_or("Chart not found")?;
        Ok(ResolvedChartExportTarget {
            chart_label: Some(ch.label.clone()),
            jd_ut: jd_ut.unwrap_or(ch.jd_ut),
            lat: lat.or(ch.lat).unwrap_or(51.4769),
            lon: lon.or(ch.lon).unwrap_or(0.0),
            hsys: hsys.unwrap_or(&ch.hsys).to_string(),
            sidereal_ayanamsa: sidereal_ayanamsa.or(ch.sidereal_ayanamsa),
            varga_division: ch.varga_division.clone(),
            varga_conventions: ch.varga_conventions.clone(),
        })
    } else {
        Ok(ResolvedChartExportTarget {
            chart_label: None,
            jd_ut: jd_ut.unwrap_or_else(crate::ops::utc_now_jd),
            lat: lat.unwrap_or(51.4769),
            lon: lon.unwrap_or(0.0),
            hsys: hsys.unwrap_or("W").to_string(),
            sidereal_ayanamsa,
            varga_division: None,
            varga_conventions: None,
        })
    }
}

#[allow(clippy::too_many_arguments)]
pub fn export_artifact_document(
    artifact_kind: &str,
    format_str: &str,
    case_id: Option<&str>,
    item_id: Option<&str>,
    jd_ut: Option<f64>,
    lat: Option<f64>,
    lon: Option<f64>,
    hsys: Option<&str>,
    sidereal_ayanamsa: Option<i32>,
    title: Option<&str>,
    year: Option<i32>,
    lot_index: Option<u8>,
    varga_division: Option<&str>,
    output_path: Option<&str>,
) -> Result<ExportedDocumentPayload, String> {
    let format = DocumentExportFormat::from_str_loose(format_str)?;
    let kind = artifact_kind.trim().to_ascii_lowercase();
    let cases_root = crate::cases::resolve_vault_cases_dir();

    match kind.as_str() {
        "case" => {
            let cid = case_id.ok_or("case_id is required for case export")?;
            let case_rec =
                crate::cases::get_case(cid).ok_or_else(|| format!("Case '{cid}' not found"))?;
            export_case_document(&case_rec, format, output_path)
        }
        "calculation" => {
            let cid = case_id.ok_or("case_id is required for calculation export")?;
            let calc_id = item_id.ok_or("item_id (calc_id) is required for calculation export")?;
            let case_rec =
                crate::cases::get_case(cid).ok_or_else(|| format!("Case '{cid}' not found"))?;
            let calc = case_rec
                .calculations
                .iter()
                .find(|c| c.id == calc_id)
                .ok_or_else(|| format!("Calculation '{calc_id}' not found"))?;
            export_calculation_document(calc, format, output_path)
        }
        "zr" => {
            let t = resolve_chart_export_target_in_dir(
                &cases_root,
                case_id,
                item_id,
                jd_ut,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa,
            )?;
            let lot_idx = lot_index.unwrap_or(0);
            let lot = match lot_idx {
                1 => crate::lots::HermeticLot::Spirit,
                2 => crate::lots::HermeticLot::Eros,
                3 => crate::lots::HermeticLot::Victory,
                4 => crate::lots::HermeticLot::Necessity,
                5 => crate::lots::HermeticLot::Courage,
                6 => crate::lots::HermeticLot::Nemesis,
                _ => crate::lots::HermeticLot::Fortune,
            };
            let hchar = t.hsys.chars().next().unwrap_or('W') as i32;
            let (l1, l2) = crate::analysis::zr_periods_for_chart_lot_with_sidereal(
                t.jd_ut,
                t.lat,
                t.lon,
                hchar,
                84.0,
                lot_idx,
                t.sidereal_ayanamsa,
                None,
                &[],
            )?;
            let doc_title = title.unwrap_or("Zodiacal Releasing Report");
            export_zr_document(
                doc_title,
                &format!("{lot:?}"),
                &l1,
                &l2,
                format,
                output_path,
            )
        }
        "acg" => {
            let eff_jd = jd_ut.unwrap_or_else(crate::ops::utc_now_jd);
            let map = crate::analysis::compute_acg_map_data(eff_jd, 5.0, &[]);
            export_acg_document(title.unwrap_or("ACG Report"), &map, format, output_path)
        }
        "ephemeris" | "year_ephemeris" => {
            let yr = year.unwrap_or(2026);
            let ep = crate::sparse::compute_year_ephemeris_with_sidereal(
                yr,
                lat,
                lon,
                sidereal_ayanamsa,
                None,
                &[],
            )?;
            export_ephemeris_document(
                title.unwrap_or(&format!("Year Ephemeris {yr}")),
                &ep,
                format,
                output_path,
            )
        }
        "parts" | "arabic_parts" => {
            let t = resolve_chart_export_target_in_dir(
                &cases_root,
                case_id,
                item_id,
                jd_ut,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa,
            )?;
            let pr = crate::arabic_parts::compute_arabic_parts(
                t.jd_ut,
                t.lat,
                t.lon,
                &t.hsys,
                t.sidereal_ayanamsa,
                None,
                None,
                None,
                None,
                false,
                None,
                &[],
            )?;
            export_arabic_parts_document(title.unwrap_or("Arabic Parts"), &pr, format, output_path)
        }
        "stars" | "fixed_stars" => {
            let t = resolve_chart_export_target_in_dir(
                &cases_root,
                case_id,
                item_id,
                jd_ut,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa,
            )?;
            let sr = crate::fixed_stars::compute_fixed_stars(
                t.jd_ut,
                t.lat,
                t.lon,
                &t.hsys,
                t.sidereal_ayanamsa,
                None,
                None,
                &[],
                Some("all"),
                Some(1.5),
                Some(false),
                None,
                &[],
            )?;
            export_fixed_stars_document(title.unwrap_or("Fixed Stars"), &sr, format, output_path)
        }
        _ => {
            // "chart" default
            let t = resolve_chart_export_target_in_dir(
                &cases_root,
                case_id,
                item_id,
                jd_ut,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa,
            )?;
            let chart_title = title
                .or(t.chart_label.as_deref())
                .unwrap_or("PARABOLA Chart")
                .to_string();
            let eff_varga = varga_division
                .or(t.varga_division.as_deref())
                .map(|v| crate::vedic::varga::VargaDivision::from_code(v))
                .transpose()?;
            let mut analysis = compute_full_chart_analysis_with_sidereal(
                t.jd_ut,
                t.lat,
                t.lon,
                &t.hsys,
                t.sidereal_ayanamsa,
                None,
                &[],
            )?;
            if let Some(div) = eff_varga {
                let conv = t.varga_conventions.unwrap_or_default();
                analysis =
                    crate::vedic::varga::project_analysis_to_varga(&analysis, div, &conv, None);
            }
            let parts = crate::arabic_parts::compute_arabic_parts(
                t.jd_ut,
                t.lat,
                t.lon,
                &t.hsys,
                t.sidereal_ayanamsa,
                None,
                None,
                None,
                None,
                false,
                None,
                &[],
            )
            .ok();
            let stars = crate::fixed_stars::compute_fixed_stars(
                t.jd_ut,
                t.lat,
                t.lon,
                &t.hsys,
                t.sidereal_ayanamsa,
                None,
                None,
                &[],
                Some("all"),
                Some(1.5),
                Some(false),
                None,
                &[],
            )
            .ok();
            export_chart_analysis_document(
                &chart_title,
                &analysis,
                parts.as_ref(),
                stars.as_ref(),
                format,
                output_path,
            )
        }
    }
}

use crate::analysis::compute_full_chart_analysis_with_sidereal;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn multi_format_chart_export_covers_all_formats() {
        let analysis = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            51.5074,
            -0.1278,
            "W",
            None,
            None,
            &[],
        )
        .unwrap();
        for fmt in [
            DocumentExportFormat::Txt,
            DocumentExportFormat::Csv,
            DocumentExportFormat::Json,
            DocumentExportFormat::Markdown,
            DocumentExportFormat::Html,
        ] {
            let p = export_chart_analysis_document("J2000 Test", &analysis, None, None, fmt, None)
                .unwrap();
            assert!(p.size_bytes > 100);
            assert_eq!(p.blake3_hash8.len(), 8);
            assert!(!p.content_base64.is_empty());
        }
    }

    #[test]
    fn markdown_planet_columns_keep_lon_before_house() {
        let analysis = compute_full_chart_analysis_with_sidereal(
            2451545.0,
            51.5074,
            -0.1278,
            "W",
            None,
            None,
            &[],
        )
        .unwrap();
        let sun = analysis.planets.iter().find(|p| p.name == "Sun").unwrap();
        let doc = export_chart_analysis_document(
            "J2000 Test",
            &analysis,
            None,
            None,
            DocumentExportFormat::Markdown,
            None,
        )
        .unwrap();
        let md =
            String::from_utf8(crate::codec::decode_base64_standard(&doc.content_base64).unwrap())
                .unwrap();
        let expected_pair = format!("| {:.4}° | {} |", sun.lon, sun.house);
        assert!(
            md.contains(&expected_pair),
            "missing `{expected_pair}` in markdown:\n{md}"
        );
    }

    #[test]
    fn zr_artifact_target_inherits_saved_chart_location_houses_and_sidereal() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_export_b2_{}_{:?}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let cases_root = tmp.join("cases");
        let case_rec = crate::cases::create_case_in_dir(
            &cases_root,
            "Sidereal ZR Export",
            "person",
            "",
            Vec::new(),
            None,
            Some(crate::cases::CaseChartInput {
                label: "Lahiri Porphyry Chart".into(),
                role: "natal".into(),
                year: 1998,
                month: Some(5),
                day: Some(3),
                time_type: "EXACT".into(),
                time_str: Some("04:15:00".into()),
                location_name: Some("Mumbai".into()),
                lat: Some(19.076),
                lon: Some(72.8777),
                hsys: "O".into(),
                sidereal_ayanamsa: Some(1),
                ..Default::default()
            }),
        )
        .unwrap();
        let ch_id = &case_rec.charts[0].id;
        let resolved = resolve_chart_export_target_in_dir(
            &cases_root,
            Some(&case_rec.id),
            Some(ch_id),
            None,
            None,
            None,
            None,
            None,
        )
        .unwrap();
        assert!((resolved.lat - 19.076).abs() < 1e-4);
        assert!((resolved.lon - 72.8777).abs() < 1e-4);
        assert_eq!(resolved.hsys, "O");
        assert_eq!(resolved.sidereal_ayanamsa, Some(1));

        let _ = std::fs::remove_dir_all(&tmp);
    }
}

/// A UTC instant shown in the birth place's own time zone (falls back to UTC).
pub fn format_in_location(ndt: chrono::NaiveDateTime, loc: &Option<Location>) -> String {
    let utc_dt = chrono::DateTime::<chrono::Utc>::from_naive_utc_and_offset(ndt, chrono::Utc);

    if let Some(l) = loc {
        if let Ok(tz) = l.timezone.parse::<chrono_tz::Tz>() {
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
