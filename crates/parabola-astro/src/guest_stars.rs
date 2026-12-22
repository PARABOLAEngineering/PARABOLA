//! Historical comet / "guest star" records from `guest-stars.csv`.
//!
//! Bundles the CSV at compile time and provides visibility computation:
//! given a chart date (Julian Day UT) and an observer location, find comet
//! records that were present and — weather and sky darkness permitting —
//! visible from that location.
//!
//! The CSV is a catalogue of historical observations (Chinese annals,
//! Babylonian diaries, Greek and Roman sources, …).  It records *when* and
//! *where* a comet was seen, not its orbital elements, so we cannot plot a
//! comet's RA/Dec in the sky.  What we *can* do is:
//!   1. parse each comet row's date into a Julian Day,
//!   2. compute the Sun's altitude at the observer's local midnight that night,
//!   3. treat the comet as "visible" when the sky gets dark there (Sun below the
//!      civil-twilight horizon, ≈ −6°); callers may also match the record's region.
//!
//! Dates in the CSV follow the usual historical convention: Julian calendar
//! before 15 October 1582, Gregorian from then on.

use std::sync::OnceLock;


use serde::Deserialize;

use laminar_one::bindings::{
    SE_GREG_CAL, SE_JUL_CAL, SE_SUN, SEFLG_EQUATORIAL, SEFLG_SWIEPH, swe_azalt, swe_calc_ut, swe_julday,
};

/// One row of `guest-stars.csv`.
#[derive(Debug, Clone, Deserialize)]
pub struct GuestStarEntry {
    pub year: i32,
    pub year_label: String,
    pub date: String,
    pub r#type: String,
    pub type_label: String,
    pub event: String,
    pub common_name: String,
    pub recorded_in: String,
    pub regions: String,
    pub trust: String,
    pub description: String,
    pub sources: String,
    pub source_urls: String,
    pub sources_markdown: String,
}

/// A comet event that can be shown in the sky at a given date/location.
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CometEvent {
    /// Julian Day (UT) of the event (midnight or best-guess noon for partial dates).
    pub jd_ut: f64,
    pub year: i32,
    pub year_label: String,
    pub date_label: String,
    pub event: String,
    pub common_name: String,
    pub regions: String,
    pub trust: String,
    pub description: String,
    pub sources: String,
    /// True when the Sun is below the civil-twilight horizon at the observer's
    /// location for this event's JD — i.e. the sky is dark enough to see a comet.
    pub night_at_location: bool,
    /// Sun altitude in degrees at the observer's location for this event's JD.
    pub sun_altitude_deg: f64,
}

/// All parsed guest-star entries, lazily initialised from the bundled CSV.
fn all_entries() -> &'static Vec<GuestStarEntry> {
    static CACHE: OnceLock<Vec<GuestStarEntry>> = OnceLock::new();
    CACHE.get_or_init(|| {
        let csv_text = include_str!("../../../guest-stars.csv");
        let mut rdr = csv::Reader::from_reader(csv_text.as_bytes());
        let mut out = Vec::new();
        for result in rdr.deserialize() {
            match result {
                Ok(entry) => out.push(entry),
                Err(e) => eprintln!("guest-stars.csv: skipping row: {e}"),
            }
        }
        out
    })
}

/// Only the comet-type entries (`type == "comet"`).
pub fn comet_entries() -> &'static [GuestStarEntry] {
    static CACHE: OnceLock<Vec<GuestStarEntry>> = OnceLock::new();
    CACHE.get_or_init(|| {
        all_entries()
            .iter()
            .filter(|e| e.r#type == "comet")
            .cloned()
            .collect()
    })
}

/// All entries whose type is comet-related (`"comet"` or `"uncertain"` with a
/// comet-related label), for KB/lore purposes.
pub fn comet_related_entries() -> &'static [GuestStarEntry] {
    static CACHE: OnceLock<Vec<GuestStarEntry>> = OnceLock::new();
    CACHE.get_or_init(|| {
        all_entries()
            .iter()
            .filter(|e| {
                e.r#type == "comet"
                    || (e.r#type == "uncertain"
                        && e.type_label.to_ascii_lowercase().contains("comet"))
            })
            .cloned()
            .collect()
    })
}

/// Convert a CSV year (negative = BCE, e.g. `-687` for 687 BCE) to the
/// astronomical year numbering expected by Swiss Ephemeris (year 0 = 1 BCE).
fn csv_year_to_astro(csv_year: i32) -> i32 {
    if csv_year < 0 {
        csv_year + 1
    } else {
        csv_year
    }
}

/// Map of month name/abbreviation -> month number (1..=12). Case-insensitive.
fn month_number(name: &str) -> Option<u32> {
    let n = name.trim().to_ascii_lowercase();
    match n.as_str() {
        "jan" | "january" => Some(1),
        "feb" | "february" => Some(2),
        "mar" | "march" => Some(3),
        "apr" | "april" => Some(4),
        "may" => Some(5),
        "jun" | "june" => Some(6),
        "jul" | "july" => Some(7),
        "aug" | "august" => Some(8),
        "sep" | "sept" | "september" => Some(9),
        "oct" | "october" => Some(10),
        "nov" | "november" => Some(11),
        "dec" | "december" => Some(12),
        _ => None,
    }
}

/// Best-guess month/day from the CSV `date` column.
///
/// Handles `"Mar 23"`, `"October"`, `"May-Jun"`, `"autumn"`, `"winter"`,
/// `"spring"`, `"summer"` and empty/unknown strings.  Returns `(month, day)`
/// or `None` when the date cannot be parsed (caller should use mid-year).
fn parse_month_day(date: &str) -> Option<(u32, u32)> {
    let trimmed = date.trim();
    if trimmed.is_empty() {
        return None;
    }

    // "Mon DD", "Mon D-D" (middle day) and "Mon D-Mon D" (first day) — e.g. "Mar 23", "Oct 18-20", "Aug 28-Sep 2"
    let parts: Vec<&str> = trimmed.split_whitespace().collect();
    if parts.len() >= 2 {
        if let Some(m) = month_number(parts[0]) {
            let days: Vec<u32> = parts[1].split('-').map_while(|d| d.parse::<u32>().ok()).collect();
            let d = match days.as_slice() {
                [a, b] if b >= a => (a + b) / 2,
                [a, ..] => *a,
                [] => 0,
            };
            if (1..=31).contains(&d) {
                return Some((m, d));
            }
        }
    }

    // Full month name — e.g. "October", "December", "May" -> middle of month
    if parts.len() == 1 {
        if let Some(m) = month_number(parts[0]) {
            return Some((m, 15));
        }
    }

    // "May-Jun", "Dec-Jan" — month range, use its midpoint, kept inside the record's year
    if let Some((a, b)) = trimmed.split_once('-') {
        if let (Some(ma), Some(mb)) = (month_number(a.trim()), month_number(b.trim())) {
            let mb = if mb < ma { mb + 12 } else { mb }; // the range crosses New Year
            let sum = ma + mb;
            let (m, d) = (sum / 2, if sum % 2 == 0 { 15 } else { 28 });
            return Some(if m > 12 { (12, 31) } else { (m, d) });
        }
    }

    // Seasons (Northern Hemisphere conventions)
    let lower = trimmed.to_ascii_lowercase();
    let season = match lower.as_str() {
        "spring" => Some((3, 21)),
        "summer" => Some((6, 21)),
        "autumn" | "fall" => Some((9, 23)),
        "winter" => Some((12, 21)),
        _ => None,
    };
    if let Some((m, d)) = season {
        return Some((m, d));
    }

    None
}

/// Compute the Sun's apparent altitude (degrees) at `lat`/`lon` for `jd_ut`.
fn sun_altitude_at(jd_ut: f64, lat: f64, lon: f64) -> f64 {
    let mut xx_eq = [0.0f64; 6];
    let mut serr = [0 as std::ffi::c_char; 256];
    let eq_flag = (SEFLG_SWIEPH | SEFLG_EQUATORIAL) as i32;
    if unsafe { swe_calc_ut(jd_ut, SE_SUN as i32, eq_flag, xx_eq.as_mut_ptr(), serr.as_mut_ptr()) } < 0 {
        return f64::NAN;
    }
    let mut geopos = [lon, lat, 0.0];
    let mut xin = [xx_eq[0], xx_eq[1], xx_eq[2]];
    let mut xaz = [0.0f64; 3];
    unsafe {
        swe_azalt(
            jd_ut,
            1, // SE_EQU2HOR
            geopos.as_mut_ptr(),
            0.0,
            15.0,
            xin.as_mut_ptr(),
            xaz.as_mut_ptr(),
        );
    }
    // xaz = [azimuth, geometric altitude, apparent (refracted) altitude].
    xaz[2]
}

/// Build a Julian Day from a CSV entry's year + optional month/day.
fn entry_jd(entry: &GuestStarEntry) -> f64 {
    let astro_year = csv_year_to_astro(entry.year);
    let (month, day) = parse_month_day(&entry.date).unwrap_or((7, 1));
    // Noon UT — a neutral point in the day for partial dates.
    let hour = 12.0;
    let calendar = if (astro_year, month, day) < (1582, 10, 15) { SE_JUL_CAL } else { SE_GREG_CAL };
    unsafe { swe_julday(astro_year, month as i32, day as i32, hour, calendar as i32) }
}

/// Find comet events that could be visible at the given observer date/location.
///
/// Returns entries whose event date is within `window_days` of `jd_ut`, and
/// marks each with whether it is nighttime at the observer's location (Sun
/// below −6°).  Callers can further filter by region match against
/// `CometEvent.regions`.
pub fn visible_comet_events(jd_ut: f64, lat: f64, lon: f64, window_days: f64) -> Vec<CometEvent> {
    let mut out: Vec<CometEvent> = Vec::new();
    for entry in comet_entries() {
        let ev_jd = entry_jd(entry);
        if (ev_jd - jd_ut).abs() > window_days {
            continue;
        }
        // Local mean midnight after the event's date: noon UT + 12 h, shifted by longitude.
        let sun_alt = sun_altitude_at(ev_jd + 0.5 - lon / 360.0, lat, lon);
        let night = sun_alt < -6.0;
        out.push(CometEvent {
            jd_ut: ev_jd,
            year: entry.year,
            year_label: entry.year_label.clone(),
            date_label: entry.date.clone(),
            event: entry.event.clone(),
            common_name: entry.common_name.clone(),
            regions: entry.regions.clone(),
            trust: entry.trust.clone(),
            description: entry.description.clone(),
            sources: entry.sources.clone(),
            night_at_location: night,
            sun_altitude_deg: sun_alt,
        });
    }
    out.sort_by(|a, b| a.jd_ut.partial_cmp(&b.jd_ut).unwrap_or(std::cmp::Ordering::Equal));
    out
}

/// Total number of comet entries in the catalogue.
pub fn comet_count() -> usize {
    comet_entries().len()
}

/// Total number of comet-related entries (including uncertain comet/nova).
pub fn comet_related_count() -> usize {
    comet_related_entries().len()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_comet_entries() {
        let comets = comet_entries();
        assert!(!comets.is_empty());
        assert!(comets.iter().all(|e| e.r#type == "comet"));
    }

    #[test]
    fn halley_comet_240_bce_is_present() {
        let comets = comet_entries();
        assert!(comets.iter().any(|e| e.year == -240 && e.event.contains("Halley")));
    }

    #[test]
    fn date_parsing_handles_common_formats() {
        assert_eq!(parse_month_day("Mar 23"), Some((3, 23)));
        assert_eq!(parse_month_day("October"), Some((10, 15)));
        assert_eq!(parse_month_day("May-Jun"), Some((5, 28)));
        assert_eq!(parse_month_day("Mar-May"), Some((4, 15)));
        assert_eq!(parse_month_day("Dec-Jan"), Some((12, 28)));
        assert_eq!(parse_month_day("Nov-Jan"), Some((12, 15)));
        assert_eq!(parse_month_day("Oct 18-20"), Some((10, 19)));
        assert_eq!(parse_month_day("Aug 28-Sep 2"), Some((8, 28)));
        assert_eq!(parse_month_day("autumn"), Some((9, 23)));
        assert_eq!(parse_month_day("winter"), Some((12, 21)));
        assert_eq!(parse_month_day(""), None);
    }

    #[test]
    fn csv_year_conversion() {
        // 687 BCE -> astronomical year -686
        assert_eq!(csv_year_to_astro(-687), -686);
        // 2026 CE -> 2026
        assert_eq!(csv_year_to_astro(2026), 2026);
        // 1 BCE -> year 0
        assert_eq!(csv_year_to_astro(-1), 0);
    }

    #[test]
    fn visible_comet_events_returns_sorted() {
        let jd = unsafe { swe_julday(2026, 12, 21, 12.0, SE_GREG_CAL as i32) };
        let events = visible_comet_events(jd, 51.5, -0.1, 365.0);
        let mut sorted = true;
        for w in events.windows(2) {
            if w[0].jd_ut > w[1].jd_ut {
                sorted = false;
            }
        }
        assert!(sorted);
    }

    #[test]
    fn dates_before_1582_are_julian() {
        let sn1054 = comet_like("1054", "Jul 4");
        let julian = unsafe { swe_julday(1054, 7, 4, 12.0, SE_JUL_CAL as i32) };
        assert_eq!(entry_jd(&sn1054), julian);
        // The Leonid storm of 1833 Nov 13 is a Gregorian date.
        let leonids = comet_like("1833", "Nov 13");
        assert_eq!(entry_jd(&leonids), unsafe { swe_julday(1833, 11, 13, 12.0, SE_GREG_CAL as i32) });
    }

    #[test]
    fn winter_event_is_night_at_london() {
        // A December record seen from London: dark at local midnight (was judged at noon UT before).
        let jd = unsafe { swe_julday(1680, 12, 15, 12.0, SE_GREG_CAL as i32) };
        let ev = visible_comet_events(jd, 51.5, -0.1, 30.0);
        assert!(!ev.is_empty() && ev.iter().all(|e| e.sun_altitude_deg < 0.0), "{ev:?}");
        assert!(ev.iter().any(|e| e.night_at_location));
    }

    fn comet_like(year: &str, date: &str) -> GuestStarEntry {
        GuestStarEntry { year: year.parse().unwrap(), year_label: String::new(), date: date.into(), r#type: "comet".into(), type_label: String::new(),
            event: String::new(), common_name: String::new(), recorded_in: String::new(), regions: String::new(), trust: String::new(),
            description: String::new(), sources: String::new(), source_urls: String::new(), sources_markdown: String::new() }
    }

    #[test]
    fn sun_altitude_is_sane_at_london_winter_noon() {
        // 2026-12-21 noon at London: Sun should be low but above horizon.
        let jd = unsafe { swe_julday(2026, 12, 21, 12.0, SE_GREG_CAL as i32) };
        let alt = sun_altitude_at(jd, 51.5, -0.1);
        assert!(alt.is_finite());
        assert!(alt < 20.0); // winter noon at London, Sun is low
    }
}
