use blake3;
use chrono::Utc;
use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use toml::Value as TomlValue;

type Result<T> = io::Result<T>;

use crate::location;

/// ============================================================
/// ParsedEntry — one line from the import file
/// ============================================================
#[derive(Debug)]
pub struct ParsedEntry {
    pub name: String,
    pub date: String,
    pub time: String,     // raw time text from file
    pub location: String, // raw location text
    pub is_event: bool,
    pub case_links: Vec<String>,
}

/// ============================================================
/// PUBLIC ENTRY POINT — called from dispatcher
/// ============================================================
use crate::error::{ParabolaError, ParabolaErrorKind, RecoveryResult};

/// ============================================================
/// PUBLIC ENTRY POINT — called from dispatcher
/// ============================================================
pub fn import_file(path: &str, vault_root: &Path) -> RecoveryResult<()> {
    match import_file_internal(path, vault_root) {
        Ok(_) => RecoveryResult::Success(()),
        Err(e) => RecoveryResult::Fatal(ParabolaError::new(
            ParabolaErrorKind::IoError,
            &e.to_string(),
        )),
    }
}

fn import_file_internal(path: &str, vault_root: &Path) -> Result<()> {
    let raw = fs::read_to_string(path)?;
    let ledger = vault_root.join("ledger.log");
    ensure_ledger_exists(&ledger)?;

    // Hashes already present per subject folder, read once (not once per line).
    let mut seen: HashMap<PathBuf, HashSet<String>> = HashMap::new();
    for (i, line) in raw.lines().enumerate() {
        if let Some(entry) = parse_line_fuzzy(line) {
            match create_or_skip_case(&entry, vault_root, &ledger, &mut seen) {
                Ok(ImportOutcome::Imported { case_path, hash }) => {
                    // We already logged it to the ledger, just FYI:
                    eprintln!(
                        "Imported: {} ({}) -> {}",
                        entry.name,
                        if entry.is_event { "event" } else { "natal" },
                        case_path.display()
                    );
                    eprintln!("  hash={}", hash);
                }
                Ok(ImportOutcome::SkippedDuplicate) => {
                    eprintln!("Skipped duplicate for {}", entry.name);
                }
                Err(e) => {
                    eprintln!("Import error on line {} for {}: {}", i + 1, entry.name, e);
                }
            }
        } else {
            eprintln!("Could not parse line {}: {}", i + 1, line);
        }
    }

    Ok(())
}

/// ============================================================
/// Import outcome enum
/// ============================================================
enum ImportOutcome {
    Imported { case_path: PathBuf, hash: String },
    SkippedDuplicate,
}

/// ============================================================
/// LEDGER
/// Each *new* import gets one immutable line:
///
/// 2025-02-01T03:20:11Z | IMPORT | John Doe | natal_v2.toml | hash=abcd...
/// ============================================================
fn ensure_ledger_exists(path: &Path) -> Result<()> {
    if !path.exists() {
        fs::write(path, b"### PARABOLA LEDGER ###\n")?;
    }
    Ok(())
}

fn log_import(
    ledger: &Path,
    name: &str,
    case_file: &Path,
    hash: &str,
    is_event: bool,
) -> Result<()> {
    let ts = Utc::now().to_rfc3339();
    let case_type = if is_event { "event" } else { "natal" };
    let line = format!(
        "{ts} | IMPORT | {name} | {case_type} | {} | hash={hash}\n",
        case_file.file_name().unwrap_or_default().to_string_lossy()
    );

    let mut file = fs::OpenOptions::new().append(true).open(ledger)?;
    file.write_all(line.as_bytes())?;
    Ok(())
}

/// ============================================================
/// SAFE FILE WRITING — never overwrite, version if needed
/// ============================================================
fn write_case_safely(folder: &Path, base: &str, content: &str) -> Result<PathBuf> {
    let mut candidate = folder.join(format!("{}.toml", base));
    let mut n = 2;

    // create_new fails atomically if the path exists (or is a symlink), so no race.
    loop {
        match fs::OpenOptions::new().write(true).create_new(true).open(&candidate) {
            Ok(mut f) => {
                f.write_all(content.as_bytes())?;
                return Ok(candidate);
            }
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => {
                candidate = folder.join(format!("{}_v{}.toml", base, n));
                n += 1;
            }
            Err(e) => return Err(e),
        }
    }
}

/// TIME CLASSIFICATION
///
/// - sunrise/noon/unknown/blank/etc → UNKNOWN
/// - any numeric-ish time → EXACT
///
/// We store:
///   time_raw  = original user text
///   time      = "unknown" or the raw text again
///   time_type = "EXACT" or "UNKNOWN"
/// ============================================================
fn classify_time(raw: &str) -> (String, String, String) {
    let raw_trim = raw.trim();
    let time_raw = raw_trim.to_string();

    if raw_trim.is_empty() {
        return (time_raw, "unknown".to_string(), "UNKNOWN".to_string());
    }

    let lower = raw_trim.to_lowercase();

    // Keywords that indicate the time is not actual clock time
    const UNKNOWN_KEYWORDS: [&str; 9] = [
        "sunrise",
        "noon",
        "solar noon",
        "sun up",
        "untimed",
        "unknown",
        "?",
        "approx",
        "approximate",
    ];

    if UNKNOWN_KEYWORDS
        .iter()
        .any(|kw| lower == *kw || lower.contains(kw))
    {
        return (time_raw, "unknown".to_string(), "UNKNOWN".to_string());
    }

    // If we got here, it's considered an actual time (or at least user-entered exact-ish)
    (
        time_raw,
        raw_trim.to_string(), // keep formatting as-is for now
        "EXACT".to_string(),
    )
}

/// ============================================================
/// HASH COMPUTATION — to detect duplicates
///
/// We deliberately hash only the *input-level* information:
///   - name, date, time_raw, location, is_event
/// so that improvements to geolocation don't create "new" charts.
/// ============================================================
fn compute_entry_hash(entry: &ParsedEntry, time_raw: &str, time_type: &str) -> String {
    let mut hasher = blake3::Hasher::new();

    hasher.update(entry.name.as_bytes());
    hasher.update(b"\0");
    hasher.update(entry.date.as_bytes());
    hasher.update(b"\0");
    hasher.update(time_raw.as_bytes());
    hasher.update(b"\0");
    hasher.update(time_type.as_bytes());
    hasher.update(b"\0");
    hasher.update(entry.location.as_bytes());
    hasher.update(b"\0");
    hasher.update(if entry.is_event { b"event" } else { b"natal" });

    let hash = hasher.finalize();
    hash.to_hex().to_string()
}

/// Hashes of every case already in a subject folder
fn subject_hashes(subject_folder: &Path) -> HashSet<String> {
    let mut out = HashSet::new();
    let Ok(entries) = fs::read_dir(subject_folder) else {
        return out;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.extension().and_then(|e| e.to_str()) != Some("toml") {
            continue;
        }
        let Ok(content) = fs::read_to_string(&path) else {
            continue;
        };
        if let Ok(value) = content.parse::<TomlValue>() {
            if let Some(h) = value.get("hash").and_then(|v| v.as_str()) {
                out.insert(h.to_string());
            }
        }
    }
    out
}

/// Zero-allocation scanner equivalent to `([A-Za-z]+\.?\s+\d{1,2},?\s+\d{4})`.
fn extract_month_day_year(dt: &str) -> Option<String> {
    let b = dt.as_bytes();
    let n = b.len();
    let mut start = 0;
    while start < n {
        if !b[start].is_ascii_alphabetic() {
            start += 1;
            continue;
        }
        let mut i = start;
        while i < n && b[i].is_ascii_alphabetic() {
            i += 1;
        }
        let word_end = i;
        if i < n && b[i] == b'.' {
            i += 1;
        }
        let ws1 = i;
        while i < n && b[i].is_ascii_whitespace() {
            i += 1;
        }
        if i > ws1 && i < n && b[i].is_ascii_digit() {
            let d1_start = i;
            i += 1;
            if i < n && b[i].is_ascii_digit() {
                i += 1;
            }
            let _ = d1_start;
            if i < n && b[i] == b',' {
                i += 1;
            }
            let ws2 = i;
            while i < n && b[i].is_ascii_whitespace() {
                i += 1;
            }
            if i > ws2 && i + 4 <= n && b[i..i + 4].iter().all(|c| c.is_ascii_digit()) {
                return Some(dt[start..i + 4].trim().to_string());
            }
        }
        start = word_end;
    }
    None
}

/// Zero-regex scanner equivalent to `(\d{1,2}:\d{2}\s*(?:am|pm|AM|PM)?)`.
fn extract_hh_mm_ampm(dt: &str) -> Option<String> {
    let b = dt.as_bytes();
    let n = b.len();
    for start in 0..n {
        if !b[start].is_ascii_digit() {
            continue;
        }
        let colon_pos = if start + 1 < n && b[start + 1] == b':' {
            start + 1
        } else if start + 2 < n && b[start + 1].is_ascii_digit() && b[start + 2] == b':' {
            start + 2
        } else {
            continue;
        };
        let min_pos = colon_pos + 1;
        if min_pos + 2 > n || !b[min_pos].is_ascii_digit() || !b[min_pos + 1].is_ascii_digit() {
            continue;
        }
        let mut end = min_pos + 2;
        let mut scan = end;
        while scan < n && b[scan].is_ascii_whitespace() {
            scan += 1;
        }
        if scan + 2 <= n {
            let suffix = &b[scan..scan + 2];
            if suffix.eq_ignore_ascii_case(b"am") || suffix.eq_ignore_ascii_case(b"pm") {
                end = scan + 2;
            }
        }
        return Some(dt[start..end].trim().to_string());
    }
    None
}

/// ============================================================
/// FUZZY PARSER — tolerant of your big list format
/// ============================================================
pub fn parse_line_fuzzy(line: &str) -> Option<ParsedEntry> {
    let l = line.trim();
    if l.is_empty() {
        return None;
    }

    // Flags
    let is_event = l.contains("--event");

    let mut case_links = Vec::new();
    if let Some(idx) = l.find("--cases") {
        if let Some(start) = l[idx..].find('"') {
            let start = idx + start + 1;
            if let Some(end) = l[start..].find('"') {
                let end = start + end;
                let inside = &l[start..end];
                case_links = inside
                    .split(',')
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
                    .collect();
            }
        }
    }

    // Remove flags for parsing
    let clean = l.split("--").next().unwrap().trim();

    let parts: Vec<&str> = clean
        .split('\t')
        .flat_map(|s| s.split("  "))
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect();

    if parts.len() < 3 {
        return None;
    }

    // Name (drop leading index numbers)
    let name = parts[0]
        .trim_start_matches(|c: char| c.is_ascii_digit())
        .trim()
        .to_string();

    let dt = parts[1];

    // Date
    let date = extract_month_day_year(dt)?;

    // Time (whatever looks like time part, but we don't need to parse it fully)
    let time = extract_hh_mm_ampm(dt).unwrap_or_else(|| dt.trim().to_string());

    // Location is the third part
    let location = parts[2].to_string();

    Some(ParsedEntry {
        name,
        date,
        time,
        location,
        is_event,
        case_links,
    })
}

/// ============================================================
/// High-level: create subject + cases, or skip if duplicate
/// ============================================================
fn create_or_skip_case(
    entry: &ParsedEntry,
    vault_root: &Path,
    ledger: &Path,
    seen: &mut HashMap<PathBuf, HashSet<String>>,
) -> Result<ImportOutcome> {
    let (time_raw, time_norm, time_type) = classify_time(&entry.time);

    let hash = compute_entry_hash(entry, &time_raw, &time_type);

    // Names come from the imported file: never let one leave the cases folder.
    let subject_path = vault_root.join("cases").join(case_dir_name(&entry.name)?);
    fs::create_dir_all(&subject_path)?;

    // If any existing case for this subject has this hash → skip
    let hashes = seen
        .entry(subject_path.clone())
        .or_insert_with(|| subject_hashes(&subject_path));
    if hashes.contains(&hash) {
        return Ok(ImportOutcome::SkippedDuplicate);
    }

    // Otherwise, create new primary + linked cases
    let case_path = create_subject(
        entry,
        &subject_path,
        vault_root,
        &hash,
        &time_raw,
        &time_norm,
        &time_type,
    )?;

    // Log to ledger
    log_import(ledger, &entry.name, &case_path, &hash, entry.is_event)?;
    seen.entry(subject_path).or_default().insert(hash.clone());

    Ok(ImportOutcome::Imported { case_path, hash })
}

/// ============================================================
/// CASE CREATION
/// ============================================================
fn create_subject(
    entry: &ParsedEntry,
    subject_folder: &Path,
    vault_root: &Path,
    hash: &str,
    time_raw: &str,
    time_norm: &str,
    time_type: &str,
) -> Result<PathBuf> {
    // PRIMARY CASE
    let primary_path =
        create_primary_case(entry, subject_folder, hash, time_raw, time_norm, time_type)?;

    // SECONDARY LINKS
    link_case_to_subjects(entry, vault_root, hash, time_raw, time_norm, time_type)?;

    Ok(primary_path)
}

fn build_case_toml(
    header_key: &str,
    header_val: &str,
    case_type: &str,
    entry: &ParsedEntry,
    hash: &str,
    time_raw: &str,
    time_norm: &str,
    time_type: &str,
) -> String {
    use toml::{Table, Value};
    let mut birth = Table::new();
    birth.insert("date".into(), Value::String(entry.date.clone()));
    birth.insert("time_raw".into(), Value::String(time_raw.into()));
    birth.insert("time".into(), Value::String(time_norm.into()));
    birth.insert("time_type".into(), Value::String(time_type.into()));
    birth.insert("location".into(), Value::String(entry.location.clone()));
    if let Some(loc) = location::find_city(&entry.location) {
        birth.insert("location_resolved".into(), Value::Boolean(true));
        birth.insert("lat".into(), Value::Float(loc.latitude as f64));
        birth.insert("lon".into(), Value::Float(loc.longitude as f64));
        birth.insert("country".into(), Value::String(loc.country_code.to_string()));
        birth.insert("admin1".into(), Value::String(loc.admin1_code.to_string()));
    } else {
        birth.insert("location_resolved".into(), Value::Boolean(false));
    }
    let mut root = Table::new();
    root.insert(header_key.into(), Value::String(header_val.into()));
    root.insert("type".into(), Value::String(case_type.into()));
    root.insert("hash".into(), Value::String(hash.into()));
    root.insert("birth".into(), Value::Table(birth));
    toml::to_string(&root).unwrap_or_default()
}

/// Create the natal/event record under the subject's own folder
fn create_primary_case(
    entry: &ParsedEntry,
    subject_folder: &Path,
    hash: &str,
    time_raw: &str,
    time_norm: &str,
    time_type: &str,
) -> Result<PathBuf> {
    let case_name = if entry.is_event { "event" } else { "natal" };
    let toml = build_case_toml(
        "name",
        &entry.name,
        case_name,
        entry,
        hash,
        time_raw,
        time_norm,
        time_type,
    );
    write_case_safely(subject_folder, case_name, &toml)
}

/// Create linked event cases under OTHER subjects
fn link_case_to_subjects(
    entry: &ParsedEntry,
    vault_root: &Path,
    hash: &str,
    time_raw: &str,
    time_norm: &str,
    time_type: &str,
) -> Result<()> {
    for linked_subject in &entry.case_links {
        let linked = linked_subject.trim();
        if linked.is_empty() {
            continue;
        }
        let linked_path = vault_root.join("cases").join(case_dir_name(linked)?);
        fs::create_dir_all(&linked_path)?;

        let base = format!("{}.event", case_dir_name(&entry.name)?);
        let toml = build_case_toml(
            "source_subject",
            &entry.name,
            "event",
            entry,
            hash,
            time_raw,
            time_norm,
            time_type,
        );
        let _ = write_case_safely(&linked_path, &base, &toml)?;
    }
    Ok(())
}

/// A subject or case name usable as one folder inside `cases/`.
fn case_dir_name(name: &str) -> Result<&str> {
    if crate::cases::is_safe_segment(name) && !name.contains([':', '\0']) {
        Ok(name)
    } else {
        Err(io::Error::new(io::ErrorKind::InvalidInput, format!("'{name}' cannot be a case name")))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn imported_names_cannot_leave_the_cases_folder() {
        for bad in ["../../etc", "..", "a/b", "a\\b", "C:evil", "/abs"] {
            assert!(case_dir_name(bad).is_err(), "{bad}");
        }
        assert_eq!(case_dir_name("Ana María").unwrap(), "Ana María");
    }

    #[test]
    fn fuzzy_parser_handles_tab_double_space_ampm_24h_and_flags() {
        let p1 = parse_line_fuzzy(
            "12 Ada Lovelace  Dec. 10, 1815 1:00 pm  London, England --cases \"math, computing\"",
        )
        .unwrap();
        assert_eq!(p1.name, "Ada Lovelace");
        assert_eq!(p1.date, "Dec. 10, 1815");
        assert_eq!(p1.time, "1:00 pm");
        assert_eq!(p1.location, "London, England");
        assert!(!p1.is_event);
        assert_eq!(p1.case_links, vec!["math", "computing"]);

        let p2 = parse_line_fuzzy("Nikola Tesla\tJuly 10, 1856 00:05 AM\tSmiljan, Croatia --event")
            .unwrap();
        assert_eq!(p2.name, "Nikola Tesla");
        assert_eq!(p2.date, "July 10, 1856");
        assert_eq!(p2.time, "00:05 AM");
        assert!(p2.is_event);

        let p3 = parse_line_fuzzy("Galileo Galilei  Feb 15, 1564 15:30  Pisa, Italy").unwrap();
        assert_eq!(p3.date, "Feb 15, 1564");
        assert_eq!(p3.time, "15:30");

        let p4 = parse_line_fuzzy("Socrates  May 7, 1900 unknown  Athens, Greece").unwrap();
        assert_eq!(p4.date, "May 7, 1900");
        assert_eq!(p4.time, "May 7, 1900 unknown");

        assert!(parse_line_fuzzy("").is_none());
        assert!(parse_line_fuzzy("NoDateHere  1900  London").is_none());
    }

    #[test]
    fn toml_injection_is_escaped_and_files_never_overwritten() {
        let e = ParsedEntry {
            name: "N\"x\n[evil]".into(),
            date: "Jan 1, 2000".into(),
            time: "12:00".into(),
            location: "Paris\", lat = 999, x = \"\n]".into(),
            is_event: false,
            case_links: vec![],
        };
        let t = build_case_toml("name", &e.name, "natal", &e, "h", "12:00", "12:00", "exact");
        let v: toml::Table = t.parse().unwrap();
        assert_eq!(v["name"].as_str().unwrap(), e.name);
        assert_eq!(v["birth"]["location"].as_str().unwrap(), e.location);
        assert!(v.get("evil").is_none() && v["birth"].get("x").is_none());

        let d = std::env::temp_dir().join(format!("imp_{}", std::process::id()));
        fs::create_dir_all(&d).unwrap();
        let a = write_case_safely(&d, "natal", "1").unwrap();
        let b = write_case_safely(&d, "natal", "2").unwrap();
        assert_ne!(a, b);
        assert_eq!(fs::read_to_string(&a).unwrap(), "1");
        let _ = fs::remove_dir_all(&d);
    }
}
