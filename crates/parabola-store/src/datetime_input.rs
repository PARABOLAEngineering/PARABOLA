//! One forgiving date/time reader for every layer (CLI, intents, app), and
//! "what time was it there" for display.
//!
//! Reads what people actually type:
//! - dates: `2026-12-02`, `12/2/2026`, `2/12/26`, `2.12.2026`, `Dec 2 2026`,
//!   `2 December 2026`, `December 2nd, 2026`, `Wed, Dec 2`, `1998`,
//!   `March 1998`, `today`, `tomorrow`, `yesterday`, `now`, `44 BCE`,
//!   `JD 2451545.0`, `J2000`, ISO 8601 `2026-12-02T18:12:00Z`;
//! - times: `6pm`, `6:12 pm`, `6.12pm`, `18:12`, `18:12:30`, `18h12`,
//!   `noon`, `midnight`, `sunrise`, `unknown`;
//! - zones: `UTC`/`GMT`/`Z`, `+05:30`, `UTC-4`, IANA names
//!   (`America/New_York`) and common abbreviations (`EST`, `CET`, `IST`...).
//!
//! Numeric dates use the preferred day/month order unless one number can
//! only be a day (e.g. `25/12`), and say which reading was used.

use chrono::{Datelike, NaiveDate, NaiveDateTime, Offset, TimeZone, Timelike};
use chrono_tz::Tz;
use serde::{Deserialize, Serialize};

use crate::patterns::{DE441_SEARCH_MAX_JD, DE441_SEARCH_MIN_JD};

const OUT_OF_RANGE: &str = "That's outside the ephemeris (about 13,200 BCE to 17,190 CE)";

fn in_range(jd: f64) -> Result<f64, String> {
    if jd.is_finite() && (DE441_SEARCH_MIN_JD..=DE441_SEARCH_MAX_JD).contains(&jd) {
        Ok(jd)
    } else {
        Err(OUT_OF_RANGE.to_string())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum DateOrder {
    /// month/day/year (US)
    #[default]
    Mdy,
    /// day/month/year (most of the world)
    Dmy,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", tag = "kind")]
pub enum TimeOfDay {
    Exact { hour: u32, minute: u32, second: u32 },
    Noon,
    Midnight,
    Sunrise,
    Unknown,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ZoneSpec {
    Offset(i32), // minutes east of UTC
    Iana(String),
}

#[derive(Debug, Clone, PartialEq)]
pub struct ParsedDateTime {
    pub year: i32,
    pub month: Option<u32>,
    pub day: Option<u32>,
    pub time: TimeOfDay,
    pub zone: Option<ZoneSpec>,
    /// Set when the input was a Julian Day (already UT).
    pub jd_ut: Option<f64>,
    /// "now" (the time is the current instant, not a wall clock).
    pub is_now: bool,
    pub notes: Vec<String>,
}

const MONTHS: [&str; 12] = [
    "january",
    "february",
    "march",
    "april",
    "may",
    "june",
    "july",
    "august",
    "september",
    "october",
    "november",
    "december",
];

fn month_from_word(w: &str) -> Option<u32> {
    let w = w.trim_end_matches('.');
    if w.len() < 3 {
        return None;
    }
    MONTHS
        .iter()
        .position(|m| {
            m.starts_with(w) || (w.len() >= 4 && m.get(..4).is_some_and(|p| w.starts_with(p)))
        })
        .map(|i| i as u32 + 1)
        .or(if w == "sept" { Some(9) } else { None })
}

const WEEKDAYS: [&str; 7] = [
    "monday",
    "tuesday",
    "wednesday",
    "thursday",
    "friday",
    "saturday",
    "sunday",
];

fn is_weekday(w: &str) -> bool {
    let w = w.trim_end_matches('.');
    w.len() >= 3 && WEEKDAYS.iter().any(|d| d.starts_with(w))
}

/// Common abbreviations -> IANA zone (follows daylight time) or fixed offset.
fn zone_abbreviation(w: &str) -> Option<ZoneSpec> {
    let iana = |s: &str| Some(ZoneSpec::Iana(s.to_string()));
    match w {
        "utc" | "gmt" | "z" | "ut" => Some(ZoneSpec::Offset(0)),
        "est" | "edt" | "et" => iana("America/New_York"),
        "cst" | "cdt" | "ct" => iana("America/Chicago"),
        "mst" | "mdt" | "mt" => iana("America/Denver"),
        "pst" | "pdt" | "pt" => iana("America/Los_Angeles"),
        "akst" | "akdt" => iana("America/Anchorage"),
        "hst" => iana("Pacific/Honolulu"),
        "bst" => iana("Europe/London"),
        "wet" | "west" => iana("Europe/Lisbon"),
        "cet" | "cest" => iana("Europe/Paris"),
        "eet" | "eest" => iana("Europe/Athens"),
        "msk" => iana("Europe/Moscow"),
        "ist" => iana("Asia/Kolkata"),
        "jst" => iana("Asia/Tokyo"),
        "kst" => iana("Asia/Seoul"),
        "aest" | "aedt" => iana("Australia/Sydney"),
        "nzst" | "nzdt" => iana("Pacific/Auckland"),
        _ => None,
    }
}

/// "+05:30", "-4", "+0530", "utc+2", "gmt-03:00" -> minutes east of UTC.
fn parse_offset(s: &str) -> Option<i32> {
    let s = s.trim_start_matches("utc").trim_start_matches("gmt");
    let (sign, rest) = match s.chars().next()? {
        '+' => (1, &s[1..]),
        '-' | '−' => (-1, &s[s.chars().next()?.len_utf8()..]),
        _ => return None,
    };
    if !rest.is_ascii() {
        return None;
    }
    let (h, m) = if let Some((h, m)) = rest.split_once(':') {
        (h.parse::<i32>().ok()?, m.parse::<i32>().ok()?)
    } else if rest.len() == 4 {
        (
            rest[..2].parse::<i32>().ok()?,
            rest[2..].parse::<i32>().ok()?,
        )
    } else {
        (rest.parse::<i32>().ok()?, 0)
    };
    ((0..=14).contains(&h) && (0..60).contains(&m)).then_some(sign * (h * 60 + m))
}

fn strip_ordinal(w: &str) -> &str {
    for suf in ["st", "nd", "rd", "th"] {
        if let Some(n) = w.strip_suffix(suf)
            && !n.is_empty()
            && n.chars().all(|c| c.is_ascii_digit())
        {
            return n;
        }
    }
    w
}

/// Reads one time token (possibly with a following am/pm token).
fn parse_time_token(tok: &str, next: Option<&str>) -> Option<(TimeOfDay, bool)> {
    match tok {
        "noon" | "midday" => return Some((TimeOfDay::Noon, false)),
        "midnight" => return Some((TimeOfDay::Midnight, false)),
        "sunrise" | "dawn" => return Some((TimeOfDay::Sunrise, false)),
        "unknown" | "?" | "notime" => return Some((TimeOfDay::Unknown, false)),
        _ => {}
    }
    let (body, mut meridiem, consumed_next) = {
        let lower = tok;
        if let Some(b) = lower
            .strip_suffix("am")
            .or_else(|| lower.strip_suffix("a.m."))
            .or_else(|| lower.strip_suffix('a'))
        {
            (b, Some(false), false)
        } else if let Some(b) = lower
            .strip_suffix("pm")
            .or_else(|| lower.strip_suffix("p.m."))
            .or_else(|| lower.strip_suffix('p'))
        {
            (b, Some(true), false)
        } else {
            match next {
                Some("am" | "a.m." | "a") => (lower, Some(false), true),
                Some("pm" | "p.m." | "p") => (lower, Some(true), true),
                _ => (lower, None, false),
            }
        }
    };
    if body.is_empty() || !body.chars().next()?.is_ascii_digit() {
        return None;
    }
    let parts: Vec<&str> = body
        .split([':', '.', 'h'])
        .filter(|p| !p.is_empty())
        .collect();
    // A bare number is a time only with am/pm ("6pm"), or "18h".
    if parts.len() == 1 && meridiem.is_none() && !body.ends_with('h') {
        return None;
    }
    // "2.12" without am/pm is more likely a date than a time.
    if parts.len() >= 2 && meridiem.is_none() && body.contains('.') && !body.contains(':') {
        return None;
    }
    let mut h: u32 = parts.first()?.parse().ok()?;
    let m: u32 = parts.get(1).map_or(Some(0), |p| p.parse().ok())?;
    let s: u32 = parts.get(2).map_or(Some(0), |p| p.parse().ok())?;
    if parts.len() > 3 || m > 59 || s > 59 {
        return None;
    }
    match meridiem.take() {
        Some(pm) => {
            if !(1..=12).contains(&h) {
                return None;
            }
            h = match (h, pm) {
                (12, false) => 0,
                (12, true) => 12,
                (h, true) => h + 12,
                (h, false) => h,
            };
        }
        None if h > 23 => return None,
        None => {}
    }
    Some((
        TimeOfDay::Exact {
            hour: h,
            minute: m,
            second: s,
        },
        consumed_next,
    ))
}

fn expand_two_digit_year(y: i32, today: NaiveDate) -> i32 {
    let this = today.year() % 100;
    let century = today.year() - this;
    if y <= this + 10 {
        century + y
    } else {
        century - 100 + y
    }
}

/// Parses free text into calendar fields. [today] anchors words like
/// "tomorrow" and two-digit years.
pub fn parse_datetime_input(
    raw: &str,
    order: DateOrder,
    today: NaiveDate,
) -> Result<ParsedDateTime, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Type a date, like Dec 2 2026 6:12 pm".to_string());
    }
    let lower = trimmed.to_lowercase();
    let mut notes = Vec::new();
    let mk = |year, month, day, time, zone, jd_ut, is_now, notes| ParsedDateTime {
        year,
        month,
        day,
        time,
        zone,
        jd_ut,
        is_now,
        notes,
    };

    // Julian Days and epochs.
    if lower == "j2000" || lower == "j2000.0" {
        return Ok(mk(
            2000,
            Some(1),
            Some(1),
            TimeOfDay::Noon,
            Some(ZoneSpec::Offset(0)),
            Some(2451545.0),
            false,
            notes,
        ));
    }
    for prefix in ["jd:", "jd ", "jd"] {
        if let Some(rest) = lower.strip_prefix(prefix)
            && let Ok(jd) = rest.trim().parse::<f64>()
            && jd.is_finite()
        {
            return Ok(mk(
                0,
                None,
                None,
                TimeOfDay::Unknown,
                None,
                Some(jd),
                false,
                notes,
            ));
        }
    }
    if let Ok(v) = lower.parse::<f64>()
        && v.is_finite()
        && ((lower.contains('.') && v.abs() >= 10_000.0) || v.abs() >= 100_000.0)
    {
        notes.push("Read as a Julian Day".to_string());
        return Ok(mk(
            0,
            None,
            None,
            TimeOfDay::Unknown,
            None,
            Some(v),
            false,
            notes,
        ));
    }

    // ISO 8601 with T separator.
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(trimmed) {
        let off = dt.offset().fix().local_minus_utc() / 60;
        let n = dt.naive_local();
        return Ok(mk(
            n.year(),
            Some(n.month()),
            Some(n.day()),
            TimeOfDay::Exact {
                hour: n.hour(),
                minute: n.minute(),
                second: n.second(),
            },
            Some(ZoneSpec::Offset(off)),
            None,
            false,
            notes,
        ));
    }

    // Tokenize: commas, "at", "on" and "of" are noise; "T" between date and time splits.
    let cleaned = lower
        .replace(',', " ")
        .replace(" at ", " ")
        .replace(" on ", " ")
        .replace(" of ", " ");
    let cleaned = if let Some((d, t)) = cleaned.split_once('t')
        && d.len() == 10
        && d.chars().filter(|c| *c == '-').count() == 2
    {
        format!("{d} {t}")
    } else {
        cleaned
    };
    let mut toks: Vec<String> = cleaned.split_whitespace().map(str::to_string).collect();

    // Era suffix.
    let mut bce = false;
    if let Some(last) = toks.last().cloned() {
        match last.trim_end_matches('.') {
            "bce" | "bc" | "b.c" => {
                bce = true;
                toks.pop();
            }
            "ce" | "ad" | "a.d" => {
                toks.pop();
            }
            _ => {}
        }
    }

    // Zone: IANA name, abbreviation or offset at the end ("6pm EST", "18:00 +05:30").
    let mut zone = None;
    if let Some(last) = toks.last().cloned() {
        if last.contains('/') && last.chars().next().is_some_and(|c| c.is_alphabetic()) {
            let canonical: String = last
                .split('/')
                .map(|p| {
                    p.split('_')
                        .map(|w| {
                            let mut c = w.chars();
                            c.next()
                                .map(|f| f.to_uppercase().collect::<String>() + c.as_str())
                                .unwrap_or_default()
                        })
                        .collect::<Vec<_>>()
                        .join("_")
                })
                .collect::<Vec<_>>()
                .join("/");
            if canonical.parse::<Tz>().is_ok() {
                zone = Some(ZoneSpec::Iana(canonical));
                toks.pop();
            }
        } else if let Some(z) = zone_abbreviation(&last) {
            zone = Some(z);
            toks.pop();
        } else if let Some(m) = parse_offset(&last) {
            // "-4" alone could be a date part; only take it after a time or utc/gmt.
            if last.starts_with("utc")
                || last.starts_with("gmt")
                || last.contains(':')
                || last.len() >= 3
            {
                zone = Some(ZoneSpec::Offset(m));
                toks.pop();
            }
        }
        if zone.is_none()
            && toks.len() >= 2
            && let Some(m) = parse_offset(&toks[toks.len() - 1])
            && matches!(toks[toks.len() - 2].as_str(), "utc" | "gmt")
        {
            zone = Some(ZoneSpec::Offset(m));
            toks.truncate(toks.len() - 2);
        } else if zone.is_none() && matches!(toks.last().map(String::as_str), Some("utc" | "gmt")) {
            zone = Some(ZoneSpec::Offset(0));
            toks.pop();
        }
    }

    // Time.
    let mut time = TimeOfDay::Unknown;
    let mut is_now = false;
    let mut i = 0;
    while i < toks.len() {
        let next = toks.get(i + 1).map(String::as_str);
        if let Some((t, used_next)) = parse_time_token(&toks[i], next) {
            time = t;
            toks.remove(i);
            if used_next {
                toks.remove(i);
            }
            break;
        }
        i += 1;
    }

    // Relative day words.
    let mut base: Option<NaiveDate> = None;
    toks.retain(|t| {
        match t.as_str() {
            "now" | "current" => {
                is_now = true;
                base = Some(today);
                false
            }
            "today" | "tonight" => {
                base = Some(today);
                false
            }
            "tomorrow" => {
                base = today.succ_opt();
                false
            }
            "yesterday" => {
                base = today.pred_opt();
                false
            }
            w if is_weekday(w) => false, // "Wed, Dec 2": the weekday is decoration
            _ => true,
        }
    });

    if let Some(d) = base {
        if !toks.is_empty() {
            return Err(format!("Couldn't read \"{}\"", toks.join(" ")));
        }
        return Ok(mk(
            d.year(),
            Some(d.month()),
            Some(d.day()),
            time,
            zone,
            None,
            is_now,
            notes,
        ));
    }

    // Date.
    let mut year: Option<i32> = None;
    let mut month: Option<u32> = None;
    let mut day: Option<u32> = None;
    let mut numbers: Vec<(String, u32)> = Vec::new(); // (raw, value) in order
    for t in &toks {
        let t = strip_ordinal(t.trim_end_matches('.'));
        if let Some(m) = month_from_word(t) {
            month = Some(m);
            continue;
        }
        // Compound numeric dates: 2026-12-02, 12/2/2026, 2.12.2026.
        if t.contains(['-', '/', '.'])
            && t.chars()
                .next()
                .is_some_and(|c| c.is_ascii_digit() || c == '-')
        {
            let neg = t.starts_with('-');
            let body = if neg { &t[1..] } else { t };
            let parts: Vec<&str> = body.split(['-', '/', '.']).collect();
            if parts
                .iter()
                .any(|p| p.is_empty() || !p.chars().all(|c| c.is_ascii_digit()))
            {
                return Err(format!("Couldn't read the date \"{t}\""));
            }
            let nums: Vec<i64> = parts.iter().map(|p| p.parse().unwrap_or(0)).collect();
            if parts[0].len() >= 3 || neg {
                // Year first: YYYY-MM-DD
                year = Some(if neg {
                    -(nums[0] as i32)
                } else {
                    nums[0] as i32
                });
                month = nums.get(1).map(|&v| v as u32);
                day = nums.get(2).map(|&v| v as u32);
            } else {
                for (p, v) in parts.iter().zip(nums) {
                    numbers.push((p.to_string(), v as u32));
                }
            }
            continue;
        }
        if t.chars().all(|c| c.is_ascii_digit()) && !t.is_empty() {
            numbers.push((
                t.to_string(),
                t.parse().map_err(|_| format!("Couldn't read \"{t}\""))?,
            ));
            continue;
        }
        return Err(format!("Couldn't read \"{t}\""));
    }

    // Assign loose numbers: a 3+ digit number is the year.
    if let Some(pos) = numbers.iter().position(|(r, v)| r.len() >= 3 || *v > 31) {
        let (_, v) = numbers.remove(pos);
        year = Some(v as i32);
    }
    match (month, numbers.len()) {
        (Some(_), 0) => {}
        (Some(_), 1) => {
            let (r, v) = numbers.remove(0);
            if year.is_none() && r.len() == 2 && v > 31 {
                year = Some(v as i32);
            } else {
                day = Some(v);
            }
        }
        (Some(_), 2) => {
            // "Dec 2 26": day then two-digit year
            day = Some(numbers[0].1);
            year = year.or(Some(numbers[1].1 as i32));
        }
        (None, 3) | (None, 2) => {
            let (a, b) = (numbers[0].1, numbers[1].1);
            let (m, d) = if a > 12 && b <= 12 {
                (b, a)
            } else if b > 12 && a <= 12 {
                (a, b)
            } else {
                match order {
                    DateOrder::Mdy => (a, b),
                    DateOrder::Dmy => (b, a),
                }
            };
            if a <= 12 && b <= 12 && a != b {
                notes.push(format!(
                    "Read as {} (day {d}, month {m})",
                    if (m, d) == (a, b) {
                        "month/day"
                    } else {
                        "day/month"
                    }
                ));
            }
            month = Some(m);
            day = Some(d);
            if numbers.len() == 3 && year.is_none() {
                let (r, v) = &numbers[2];
                year = Some(*v as i32);
                if r.len() <= 2 {
                    year = Some(expand_two_digit_year(*v as i32, today));
                }
            }
        }
        (None, 1) if year.is_some() => {
            return Err("Add a month name, like 12 Dec 2026".to_string());
        }
        (None, 0) => {}
        _ => return Err("Couldn't tell the day, month and year apart".to_string()),
    }
    // Two-digit year written next to a month name ("Dec 2 '26").
    if let Some(y) = year
        && (0..100).contains(&y)
        && month.is_some()
        && day.is_some()
        && !bce
    {
        year = Some(expand_two_digit_year(y, today));
    }
    let mut year = match year {
        Some(y) => y,
        // "Dec 2" with no year: this year.
        None if month.is_some() => today.year(),
        None => {
            return Err(if matches!(time, TimeOfDay::Unknown) {
                "Couldn't find a date".to_string()
            } else {
                "Add a date too, like Dec 2 2026".to_string()
            });
        }
    };
    if bce {
        // 1 BCE is astronomical year 0.
        year = 1 - year;
    }
    if let Some(m) = month
        && !(1..=12).contains(&m)
    {
        return Err(format!("There's no month {m}"));
    }
    if let (Some(m), Some(d)) = (month, day)
        && NaiveDate::from_ymd_opt(year, m, d).is_none()
    {
        return Err(format!(
            "That date doesn't exist ({} {d})",
            MONTHS[m as usize - 1][..3].to_string()
        ));
    }
    Ok(mk(year, month, day, time, zone, None, false, notes))
}

/// Where the text should be read, when it doesn't say.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DateTimeInputContext {
    /// IANA zone of the chart or place (preferred).
    #[serde(default)]
    pub timezone: Option<String>,
    #[serde(default)]
    pub location_name: Option<String>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
    /// The device's UTC offset now, used when nothing else is known.
    #[serde(default)]
    pub device_offset_minutes: Option<i32>,
    #[serde(default)]
    pub order: DateOrder,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedDateTimeInput {
    pub jd_ut: f64,
    pub year: i32,
    pub month: Option<u32>,
    pub day: Option<u32>,
    pub hour: u32,
    pub minute: u32,
    pub second: u32,
    /// "exact" | "noon" | "midnight" | "sunrise" | "unknown" | "now"
    pub time_kind: String,
    /// "exact_date" | "year_month" | "year_only"
    pub date_precision: String,
    /// IANA name, or "UTC±hh:mm" for fixed offsets.
    pub timezone: String,
    pub utc_offset_minutes: i32,
    pub notes: Vec<String>,
}

fn zone_for_place(ctx: &DateTimeInputContext) -> Option<String> {
    if let Some(tz) = &ctx.timezone
        && tz.parse::<Tz>().is_ok()
    {
        return Some(tz.clone());
    }
    if let Some(name) = ctx
        .location_name
        .as_deref()
        .filter(|n| !n.trim().is_empty())
        && let Some(c) = crate::analysis::search_cities(name, 1).into_iter().next()
    {
        return Some(c.timezone);
    }
    if let (Some(lat), Some(lon)) = (ctx.lat, ctx.lon) {
        return crate::location::nearest_city(lat, lon).map(|c| c.timezone);
    }
    None
}

fn offset_label(min: i32) -> String {
    let sign = if min < 0 { '-' } else { '+' };
    format!("UTC{sign}{:02}:{:02}", min.abs() / 60, min.abs() % 60)
}

/// Parses [raw] and turns it into a UT Julian Day, reading the wall clock in
/// the zone the text names, else the chart's place, else the device.
pub fn resolve_datetime_input(
    raw: &str,
    ctx: &DateTimeInputContext,
    today: NaiveDate,
) -> Result<ResolvedDateTimeInput, String> {
    let p = parse_datetime_input(raw, ctx.order, today)?;
    let zone_name: Option<String> = match &p.zone {
        Some(ZoneSpec::Iana(z)) => Some(z.clone()),
        Some(ZoneSpec::Offset(_)) => None,
        None => zone_for_place(ctx),
    };
    let fixed_offset: Option<i32> = match &p.zone {
        Some(ZoneSpec::Offset(m)) => Some(*m),
        Some(ZoneSpec::Iana(_)) => None,
        None if zone_name.is_none() => Some(ctx.device_offset_minutes.unwrap_or(0)),
        None => None,
    };

    if let Some(jd) = p.jd_ut {
        let jd = in_range(jd)?;
        let info = local_time_at(jd, zone_name.as_deref(), None, None);
        return Ok(ResolvedDateTimeInput {
            jd_ut: jd,
            year: info.year,
            month: Some(info.month),
            day: Some(info.day),
            hour: info.hour,
            minute: info.minute,
            second: info.second,
            time_kind: "exact".into(),
            date_precision: "exact_date".into(),
            timezone: info.timezone,
            utc_offset_minutes: info.utc_offset_minutes,
            notes: p.notes,
        });
    }
    if p.is_now {
        let jd = crate::analysis::utc_ndt_to_jd(chrono::Utc::now().naive_utc());
        let mut r = resolve_datetime_input(&format!("jd {jd}"), ctx, today)?;
        r.time_kind = "now".into();
        r.notes.clear();
        return Ok(r);
    }

    let (hour, minute, second, kind) = match p.time {
        TimeOfDay::Exact {
            hour,
            minute,
            second,
        } => (hour, minute, second, "exact"),
        TimeOfDay::Noon => (12, 0, 0, "noon"),
        TimeOfDay::Midnight => (0, 0, 0, "midnight"),
        // Charts with unknown or sunrise times are computed at local noon
        // (the app's convention); the kind tells the caller which it was.
        TimeOfDay::Sunrise => (12, 0, 0, "sunrise"),
        TimeOfDay::Unknown => (12, 0, 0, "unknown"),
    };
    let (m, d) = (p.month.unwrap_or(1), p.day.unwrap_or(1));
    let precision = match (p.month, p.day) {
        (Some(_), Some(_)) => "exact_date",
        (Some(_), None) => "year_month",
        _ => "year_only",
    };
    let ndt = NaiveDate::from_ymd_opt(p.year, m, d)
        .and_then(|date| date.and_hms_opt(hour, minute, second))
        .ok_or_else(|| "That date doesn't exist".to_string())?;

    // Years far outside the ephemeris would overflow the calendar maths.
    if !(-13_300..=17_300).contains(&p.year) {
        return Err(OUT_OF_RANGE.to_string());
    }
    let (jd, tz_label, offset) = if let Some(off) = fixed_offset {
        let utc = ndt - chrono::Duration::minutes(off as i64);
        (crate::analysis::utc_ndt_to_jd(utc), offset_label(off), off)
    } else {
        let tz_s = zone_name.unwrap_or_else(|| "UTC".into());
        let jd = crate::analysis::local_ndt_to_utc_jd(ndt, Some(&tz_s));
        let info = local_time_at(jd, Some(&tz_s), None, None);
        (jd, tz_s, info.utc_offset_minutes)
    };
    let jd = in_range(jd)?;
    Ok(ResolvedDateTimeInput {
        jd_ut: jd,
        year: p.year,
        month: p.month,
        day: p.day,
        hour,
        minute,
        second,
        time_kind: kind.into(),
        date_precision: precision.into(),
        timezone: tz_label,
        utc_offset_minutes: offset,
        notes: p.notes,
    })
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalTimeInfo {
    /// IANA name, or "UTC".
    pub timezone: String,
    /// e.g. "EST", "CET", or "+0530" where no abbreviation exists.
    pub abbreviation: String,
    pub utc_offset_minutes: i32,
    pub year: i32,
    pub month: u32,
    pub day: u32,
    pub hour: u32,
    pub minute: u32,
    pub second: u32,
    /// 0 = Monday .. 6 = Sunday
    pub weekday: u32,
}

/// The wall-clock time at a place for a UT Julian Day. The zone is
/// [timezone] if valid, else the nearest city to [lat]/[lon], else UTC.
pub fn local_time_at(
    jd_ut: f64,
    timezone: Option<&str>,
    lat: Option<f64>,
    lon: Option<f64>,
) -> LocalTimeInfo {
    // Display only: keep the calendar maths inside the range it can handle.
    let jd_ut = if jd_ut.is_finite() {
        jd_ut.clamp(DE441_SEARCH_MIN_JD, DE441_SEARCH_MAX_JD)
    } else {
        2451545.0
    };
    // Rounded to the second: a JD holds about 40 us, so 13:00 may arrive as 12:59:59.99996.
    let utc: NaiveDateTime = crate::chart_model::jd_to_utc(jd_ut);
    let tz_name = timezone
        .filter(|t| t.parse::<Tz>().is_ok())
        .map(str::to_string)
        .or_else(|| match (lat, lon) {
            (Some(a), Some(o)) => crate::location::nearest_city(a, o).map(|c| c.timezone),
            _ => None,
        })
        .filter(|t| t.parse::<Tz>().is_ok());
    match tz_name {
        Some(name) => {
            let tz: Tz = name.parse().expect("checked above");
            let local = tz.from_utc_datetime(&utc);
            let offset = local.offset().fix().local_minus_utc() / 60;
            let abbr = local.format("%Z").to_string();
            LocalTimeInfo {
                timezone: name,
                abbreviation: abbr,
                utc_offset_minutes: offset,
                year: local.year(),
                month: local.month(),
                day: local.day(),
                hour: local.hour(),
                minute: local.minute(),
                second: local.second(),
                weekday: local.weekday().num_days_from_monday(),
            }
        }
        None => LocalTimeInfo {
            timezone: "UTC".into(),
            abbreviation: "UTC".into(),
            utc_offset_minutes: 0,
            year: utc.year(),
            month: utc.month(),
            day: utc.day(),
            hour: utc.hour(),
            minute: utc.minute(),
            second: utc.second(),
            weekday: utc.weekday().num_days_from_monday(),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn today() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, 2).unwrap()
    }
    fn p(s: &str) -> ParsedDateTime {
        parse_datetime_input(s, DateOrder::Mdy, today()).unwrap_or_else(|e| panic!("{s}: {e}"))
    }
    fn ymd(x: &ParsedDateTime) -> (i32, Option<u32>, Option<u32>) {
        (x.year, x.month, x.day)
    }
    fn hm(x: &ParsedDateTime) -> Option<(u32, u32)> {
        match x.time {
            TimeOfDay::Exact { hour, minute, .. } => Some((hour, minute)),
            _ => None,
        }
    }

    #[test]
    fn reads_everyday_dates() {
        for s in [
            "2026-12-02",
            "12/2/2026",
            "12-2-2026",
            "Dec 2 2026",
            "December 2nd, 2026",
            "2 December 2026",
            "2 dec 2026",
            "Wed, Dec 2, 2026",
            "dec. 2 2026",
            "the 2nd of December 2026",
        ] {
            let s2 = s.replace("the ", "");
            assert_eq!(ymd(&p(&s2)), (2026, Some(12), Some(2)), "{s}");
        }
        assert_eq!(ymd(&p("2.12.2026")).1, Some(2)); // mdy preference on ambiguous dots
        assert_eq!(
            ymd(&parse_datetime_input("2.12.2026", DateOrder::Dmy, today()).unwrap()),
            (2026, Some(12), Some(2))
        );
        assert_eq!(ymd(&p("25/12/2026")), (2026, Some(12), Some(25))); // only a day can be 25
        assert_eq!(ymd(&p("12/2/98")), (1998, Some(12), Some(2)));
        assert_eq!(ymd(&p("12/2/26")), (2026, Some(12), Some(2)));
        assert_eq!(ymd(&p("March 1998")), (1998, Some(3), None));
        assert_eq!(ymd(&p("1998")), (1998, None, None));
        assert_eq!(ymd(&p("Dec 25")), (2026, Some(12), Some(25)));
        assert_eq!(ymd(&p("tomorrow 9am")), (2026, Some(12), Some(3)));
        assert_eq!(ymd(&p("44 BCE")), (-43, None, None));
        assert!(p("12/2/2026").notes.iter().any(|n| n.contains("month/day")));
    }

    #[test]
    fn reads_everyday_times() {
        assert_eq!(hm(&p("Dec 2 2026 6pm")), Some((18, 0)));
        assert_eq!(hm(&p("Dec 2 2026 6:12 pm")), Some((18, 12)));
        assert_eq!(hm(&p("Dec 2 2026 at 6.12pm")), Some((18, 12)));
        assert_eq!(hm(&p("2026-12-02 18:12")), Some((18, 12)));
        assert_eq!(hm(&p("2026-12-02 18h12")), Some((18, 12)));
        assert_eq!(hm(&p("2026-12-02 12am")), Some((0, 0)));
        assert_eq!(hm(&p("2026-12-02 12 pm")), Some((12, 0)));
        assert_eq!(p("2026-12-02 noon").time, TimeOfDay::Noon);
        assert_eq!(p("2026-12-02 sunrise").time, TimeOfDay::Sunrise);
        assert_eq!(p("2026-12-02").time, TimeOfDay::Unknown);
        assert!(parse_datetime_input("2026-12-02 13pm", DateOrder::Mdy, today()).is_err());
    }

    #[test]
    fn reads_zones_and_julian_days() {
        assert_eq!(
            p("Dec 2 2026 6pm EST").zone,
            Some(ZoneSpec::Iana("America/New_York".into()))
        );
        assert_eq!(p("Dec 2 2026 6pm UTC").zone, Some(ZoneSpec::Offset(0)));
        assert_eq!(
            p("Dec 2 2026 18:00 +05:30").zone,
            Some(ZoneSpec::Offset(330))
        );
        assert_eq!(
            p("Dec 2 2026 18:00 utc-4").zone,
            Some(ZoneSpec::Offset(-240))
        );
        assert_eq!(
            p("Dec 2 2026 6pm america/new_york").zone,
            Some(ZoneSpec::Iana("America/New_York".into()))
        );
        assert_eq!(p("2026-12-02T18:12:00Z").zone, Some(ZoneSpec::Offset(0)));
        assert_eq!(p("JD 2451545.0").jd_ut, Some(2451545.0));
        assert_eq!(p("2451545.0").jd_ut, Some(2451545.0));
        assert_eq!(p("J2000").jd_ut, Some(2451545.0));
    }

    #[test]
    fn rejects_nonsense_kindly() {
        for s in ["", "banana", "Feb 30 2026", "13/13/2026", "6pm"] {
            assert!(
                parse_datetime_input(s, DateOrder::Mdy, today()).is_err(),
                "{s}"
            );
        }
    }

    #[test]
    fn never_panics_on_junk() {
        for s in [
            "−",
            "+",
            "+1ä1",
            "jd",
            "jd:",
            "12/",
            "/12",
            "--",
            "utc+",
            "a.m.",
            "18h",
            "h",
            "1/2/3/4",
            "ﾐ",
            "🙂 dec 2",
            "0/0/0",
            "99999999999999999999",
            "-",
            "t",
            "2026-13-40",
            "may",
            "pm 6",
            "12:61",
            "25:00",
            "dec 32",
            "feb 29 2025",
            "feb 29 2024 25pm",
            "  ,,, ",
            "noon noon",
        ] {
            let _ = parse_datetime_input(s, DateOrder::Mdy, today());
            let _ = resolve_datetime_input(s, &DateTimeInputContext::default(), today());
        }
        assert_eq!(ymd(&p("may 5 2026")), (2026, Some(5), Some(5)));
        assert_eq!(ymd(&p("feb 29 2024")), (2024, Some(2), Some(29)));
    }

    #[test]
    fn resolves_in_the_right_zone() {
        // 6 PM in New York on Dec 2 2026 is 23:00 UT.
        let ny = DateTimeInputContext {
            timezone: Some("America/New_York".into()),
            ..Default::default()
        };
        let r = resolve_datetime_input("Dec 2 2026 6pm", &ny, today()).unwrap();
        let utc = crate::ops::jd_to_utc_precise(r.jd_ut);
        assert_eq!((utc.day(), utc.hour()), (2, 23));
        assert_eq!(r.utc_offset_minutes, -300);
        assert_eq!(r.timezone, "America/New_York");
        // The text's own zone wins over the chart's.
        let r = resolve_datetime_input("Dec 2 2026 6pm UTC", &ny, today()).unwrap();
        assert_eq!(crate::ops::jd_to_utc_precise(r.jd_ut).hour(), 18);
        // Device offset when nothing else is known.
        let dev = DateTimeInputContext {
            device_offset_minutes: Some(60),
            ..Default::default()
        };
        let r = resolve_datetime_input("2026-12-02 13:00", &dev, today()).unwrap();
        assert_eq!(crate::ops::jd_to_utc_precise(r.jd_ut).hour(), 12);
        assert_eq!(r.timezone, "UTC+01:00");
        // Unknown time: noon, flagged.
        let r = resolve_datetime_input("1998-07-14", &ny, today()).unwrap();
        assert_eq!((r.hour, r.time_kind.as_str()), (12, "unknown"));
    }

    #[test]
    fn local_time_at_a_place() {
        // J2000 = 2000-01-01 12:00 UT = 07:00 EST in New York, 12:00 WET in Lisbon.
        let ny = local_time_at(2451545.0, Some("America/New_York"), None, None);
        assert_eq!(
            (ny.hour, ny.abbreviation.as_str(), ny.utc_offset_minutes),
            (7, "EST", -300)
        );
        let lis = local_time_at(2451545.0, Some("Europe/Lisbon"), None, None);
        assert_eq!((lis.hour, lis.weekday), (12, 5)); // Saturday
        let bad = local_time_at(2451545.0, Some("Not/AZone"), None, None);
        assert_eq!(bad.timezone, "UTC");
        // Ada Lovelace, 13:00 London local mean time.
        let ada = local_time_at(2384318.042534722, Some("Europe/London"), None, None);
        assert_eq!((ada.hour, ada.minute, ada.second), (13, 0, 0));
    }
}
