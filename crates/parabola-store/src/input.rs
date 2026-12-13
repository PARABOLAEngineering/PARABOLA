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

    // Everything else people type: "Jul 14 1995", "14th July 1995",
    // "tomorrow", "2.12.26" (see crate::datetime_input).
    let today = chrono::Local::now().date_naive();
    let p = crate::datetime_input::parse_datetime_input(raw, cli_date_order(), today).ok()?;
    NaiveDate::from_ymd_opt(p.year, p.month?, p.day?)
}

/// Numeric date order for the CLI: `PARABOLA_DATE_ORDER=dmy|mdy`, else US-style
/// month first (the CLI's historical behaviour).
fn cli_date_order() -> crate::datetime_input::DateOrder {
    match std::env::var("PARABOLA_DATE_ORDER")
        .ok()
        .as_deref()
        .map(str::trim)
    {
        Some(o) if o.eq_ignore_ascii_case("dmy") => crate::datetime_input::DateOrder::Dmy,
        _ => crate::datetime_input::DateOrder::Mdy,
    }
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

    // "6pm", "6.12pm", "18h12", "midnight" (see crate::datetime_input).
    if let Ok(p) = crate::datetime_input::parse_datetime_input(
        &format!("2000-01-01 {trimmed}"),
        crate::datetime_input::DateOrder::Mdy,
        chrono::Local::now().date_naive(),
    ) {
        match p.time {
            crate::datetime_input::TimeOfDay::Exact {
                hour,
                minute,
                second,
            } => {
                return Ok(BirthTime::Known {
                    hour: hour as u8,
                    minute: minute as u8,
                    second: second as u8,
                });
            }
            crate::datetime_input::TimeOfDay::Midnight => {
                return Ok(BirthTime::Known {
                    hour: 0,
                    minute: 0,
                    second: 0,
                });
            }
            _ => {}
        }
    }

    Err(format!(
        "Invalid time format: '{}'. Try 6:12 pm, 18:12 or 6pm.",
        raw
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cli_reads_everyday_dates_and_times() {
        assert_eq!(
            parse_date("Jul 14 1995"),
            NaiveDate::from_ymd_opt(1995, 7, 14)
        );
        assert_eq!(
            parse_date("14th July 1995"),
            NaiveDate::from_ymd_opt(1995, 7, 14)
        );
        assert_eq!(
            parse_date("1995-07-14"),
            NaiveDate::from_ymd_opt(1995, 7, 14)
        );
        assert!(parse_date("banana").is_none());
        assert!(matches!(
            parse_time("6pm"),
            Ok(BirthTime::Known {
                hour: 18,
                minute: 0,
                ..
            })
        ));
        assert!(matches!(
            parse_time("6.12pm"),
            Ok(BirthTime::Known {
                hour: 18,
                minute: 12,
                ..
            })
        ));
        assert!(matches!(
            parse_time("18h12"),
            Ok(BirthTime::Known {
                hour: 18,
                minute: 12,
                ..
            })
        ));
        assert!(matches!(
            parse_time("midnight"),
            Ok(BirthTime::Known { hour: 0, .. })
        ));
        assert!(matches!(parse_time("noon"), Ok(BirthTime::Noon)));
        assert!(parse_time("25:99").is_err());
    }
}
