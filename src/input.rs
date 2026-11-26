use crate::BirthTime;
use chrono::{NaiveDate, NaiveTime, Timelike};

pub fn parse_date(raw: &str) -> Option<NaiveDate> {
    let raw = raw.trim();

    // Try standard formats
    let formats = [
        "%Y-%m-%d", "%Y/%m/%d", "%Y %m %d", "%m-%d-%Y", "%m/%d/%Y", "%m %d %Y",
        "%d-%m-%Y", // ambiguous with m-d-y but common in some places, put after m-d-y if US-centric
        "%d/%m/%Y", "%d %m %Y", "%Y%m%d", "%m%d%Y", "%m.%d.%Y",
    ];

    for fmt in formats {
        if let Ok(d) = NaiveDate::parse_from_str(raw, fmt) {
            return Some(d);
        }
    }

    None
}

pub fn parse_time(raw: &str) -> Result<BirthTime, String> {
    let trimmed = raw.trim();
    let lower = trimmed.to_lowercase();

    match lower.as_str() {
        "sunrise" => return Ok(BirthTime::Sunrise),
        "noon" => return Ok(BirthTime::Noon),
        "unknown" | "" | "?" => return Ok(BirthTime::Unknown),
        _ => {}
    };

    let formats = [
        "%H:%M:%S",
        "%H:%M",
        "%I:%M:%S %p",
        "%I:%M %p",
        "%I:%M:%S%p",
        "%I:%M%p",
        "%I %p",
        "%I%p",
        "%H.%M.%S",
        "%H.%M",
    ];

    for fmt in formats {
        if let Ok(t) = NaiveTime::parse_from_str(trimmed, fmt) {
            return Ok(BirthTime::Known {
                hour: t.hour() as u8,
                minute: t.minute() as u8,
                second: t.second() as u8,
            });
        }
    }

    Err(format!(
        "Invalid time format: '{}'. Use HH:MM[:SS] or include am/pm (e.g., 3:15 PM).",
        raw
    ))
}
