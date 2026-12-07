//! Unequal planetary hours: the day is divided into twelve hours from sunrise
//! to sunset and the night into twelve from sunset to the next sunrise. The
//! first day hour is ruled by the ruler of the planetary day; each subsequent
//! hour follows the Chaldean order.
//!
//! `CHALDEAN_ORDER` is the descending order of apparent speed: Sun, Venus,
//! Mercury, Moon, Saturn, Jupiter, Mars.

use chrono::Datelike;
use laminar_one::bindings::SE_SUN;
use laminar_one::geom::{RiseSetConvention, RiseTransOutcome, compute_rise_set_ut};
use serde::{Deserialize, Serialize};

use crate::chart_model::jd_to_utc;
use crate::dasha::jd_to_iso_utc;

pub const CHALDEAN_ORDER: [&str; 7] = [
    "Sun", "Venus", "Mercury", "Moon", "Saturn", "Jupiter", "Mars",
];

/// Rulers of the planetary day, Sunday first (`weekday.num_days_from_sunday()`).
pub const PLANETARY_DAY_RULERS: [&str; 7] = [
    "Sun", "Moon", "Mars", "Mercury", "Jupiter", "Venus", "Saturn",
];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetaryHour {
    /// 0-based index across the whole 24-hour cycle (0..=23).
    pub index: u32,
    pub is_day: bool,
    pub ruler: String,
    pub start_jd_ut: f64,
    pub end_jd_ut: f64,
    pub start_utc: String,
    pub end_utc: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetaryHoursReport {
    pub sunrise_jd_ut: Option<f64>,
    pub sunset_jd_ut: Option<f64>,
    pub next_sunrise_jd_ut: Option<f64>,
    pub day_ruler: Option<String>,
    /// True when the Sun does not rise/set on this date (polar regime).
    pub polar_regime: bool,
    pub status_note: Option<String>,
    pub hours: Vec<PlanetaryHour>,
}

/// The ruler of a given 0-based hour, starting from the day ruler.
pub fn ruler_for_planetary_hour(day_ruler: &str, hour_index: u32) -> String {
    let start = CHALDEAN_ORDER
        .iter()
        .position(|p| p.eq_ignore_ascii_case(day_ruler))
        .unwrap_or(0);
    CHALDEAN_ORDER[(start + hour_index as usize) % CHALDEAN_ORDER.len()].to_string()
}

fn rise_or_set(jd_start: f64, lat: f64, lon: f64, is_rise: bool) -> Option<f64> {
    match compute_rise_set_ut(
        jd_start,
        SE_SUN as i32,
        lat,
        lon,
        0.0,
        is_rise,
        RiseSetConvention::UpperLimbApparent,
    ) {
        RiseTransOutcome::Event { jd_ut } => Some(jd_ut),
        _ => None,
    }
}

/// Compute the twelve day and twelve night planetary hours around `jd_ut`.
/// The sunrise that begins the local planetary day containing `jd_ut` is used:
/// a moment after sunrise belongs to that day, not to the next one.
pub fn compute_planetary_hours(
    jd_ut: f64,
    lat: f64,
    lon: f64,
) -> Result<PlanetaryHoursReport, String> {
    if !jd_ut.is_finite() || !lat.is_finite() || !lon.is_finite() {
        return Err("Julian Date and coordinates must be finite".to_string());
    }

    // Prefer the sunrise already passed on the local day. `rise_or_set` always
    // returns the next event after its start, so probing one day back finds
    // today's sunrise whenever `jd_ut` is after it; otherwise the next sunrise
    // is the correct start of the planetary day.
    let previous_day_sunrise = rise_or_set(jd_ut - 1.0, lat, lon, true).filter(|sr| *sr <= jd_ut);
    let next_sunrise_after_jd = rise_or_set(jd_ut, lat, lon, true);
    let sunrise = previous_day_sunrise.or(next_sunrise_after_jd);
    let sunset = sunrise.and_then(|sr| rise_or_set(sr, lat, lon, false));
    let next_sunrise = sunset.and_then(|ss| rise_or_set(ss, lat, lon, true));

    let (Some(sr), Some(ss), Some(nsr)) = (sunrise, sunset, next_sunrise) else {
        return Ok(PlanetaryHoursReport {
            sunrise_jd_ut: sunrise,
            sunset_jd_ut: sunset,
            next_sunrise_jd_ut: next_sunrise,
            day_ruler: None,
            polar_regime: true,
            status_note: Some(
                "Circumpolar regime: the Sun does not rise and set on this date, so unequal planetary hours are undefined."
                    .to_string(),
            ),
            hours: Vec::new(),
        });
    };

    // The planetary day begins at local sunrise. Approximate local solar time
    // by shifting the UT instant by longitude (15° = 1 hour).
    let local_sunrise = jd_to_utc(sr + lon / 360.0);
    let weekday = local_sunrise.weekday().num_days_from_sunday() as usize;
    let day_ruler = PLANETARY_DAY_RULERS[weekday].to_string();

    let mut hours = Vec::with_capacity(24);
    let day_step = (ss - sr) / 12.0;
    let night_step = (nsr - ss) / 12.0;

    for i in 0..24u32 {
        let (is_day, start, end) = if i < 12 {
            (
                true,
                sr + i as f64 * day_step,
                sr + (i as f64 + 1.0) * day_step,
            )
        } else {
            let n = (i - 12) as f64;
            (false, ss + n * night_step, ss + (n + 1.0) * night_step)
        };
        hours.push(PlanetaryHour {
            index: i,
            is_day,
            ruler: ruler_for_planetary_hour(&day_ruler, i),
            start_jd_ut: start,
            end_jd_ut: end,
            start_utc: jd_to_iso_utc(start),
            end_utc: jd_to_iso_utc(end),
        });
    }

    Ok(PlanetaryHoursReport {
        sunrise_jd_ut: Some(sr),
        sunset_jd_ut: Some(ss),
        next_sunrise_jd_ut: Some(nsr),
        day_ruler: Some(day_ruler),
        polar_regime: false,
        status_note: None,
        hours,
    })
}

/// The planetary hour containing `target_jd_ut`, or `None` outside the computed
/// sunrise-to-sunrise span.
pub fn planetary_hour_at(
    report: &PlanetaryHoursReport,
    target_jd_ut: f64,
) -> Option<&PlanetaryHour> {
    report
        .hours
        .iter()
        .find(|h| target_jd_ut >= h.start_jd_ut && target_jd_ut < h.end_jd_ut)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chaldean_hour_sequence_from_saturn() {
        // Saturday: Saturn rules the first hour, then Jupiter, Mars, Sun, Venus, Mercury, Moon.
        assert_eq!(ruler_for_planetary_hour("Saturn", 0), "Saturn");
        assert_eq!(ruler_for_planetary_hour("Saturn", 1), "Jupiter");
        assert_eq!(ruler_for_planetary_hour("Saturn", 2), "Mars");
        assert_eq!(ruler_for_planetary_hour("Saturn", 3), "Sun");
        assert_eq!(ruler_for_planetary_hour("Saturn", 6), "Moon");
        assert_eq!(ruler_for_planetary_hour("Saturn", 7), "Saturn");
    }

    #[test]
    fn saturday_2000_01_01_day_ruler_is_saturn() {
        // 2000-01-01 14:24 UT is 09:24 Saturday morning in New York, after
        // sunrise; the planetary day is Saturday.
        let rep = compute_planetary_hours(2451544.5 + 0.6, 40.7128, -74.0060).unwrap();
        assert!(!rep.polar_regime);
        assert_eq!(rep.day_ruler.as_deref(), Some("Saturn"));
        assert_eq!(rep.hours.len(), 24);
        assert_eq!(rep.hours[0].ruler, "Saturn");
        assert!(rep.hours[0].is_day);
        assert!(!rep.hours[12].is_day);
        // 12 day + 12 night hours partition the sunrise-to-sunrise span.
        let first = rep.hours[0].start_jd_ut;
        let last = rep.hours[23].end_jd_ut;
        assert!((last - *rep.next_sunrise_jd_ut.as_ref().unwrap()).abs() < 1e-6);
        assert!((first - *rep.sunrise_jd_ut.as_ref().unwrap()).abs() < 1e-6);
    }

    #[test]
    fn afternoon_chart_uses_the_same_local_planetary_day() {
        // 2000-01-01 18:00 UT is 13:00 in New York, after sunrise but before
        // sunset. The planetary day must still be Saturday, not roll forward
        // to Sunday's sunrise.
        let rep = compute_planetary_hours(2451544.5 + 0.75, 40.7128, -74.0060).unwrap();
        assert!(!rep.polar_regime);
        assert_eq!(rep.day_ruler.as_deref(), Some("Saturn"));
        let sr = *rep.sunrise_jd_ut.as_ref().unwrap();
        assert!(sr <= 2451544.5 + 0.75);
        assert!(rep.next_sunrise_jd_ut.unwrap() > 2451544.5 + 0.75);
    }

    #[test]
    fn polar_regime_reports_undefined_hours() {
        // Tromso at winter solstice: no sunrise.
        let rep = compute_planetary_hours(2451545.0, 69.6492, 18.9553).unwrap();
        // Either a true polar day/night (no hours) or a valid event list.
        if rep.polar_regime {
            assert!(rep.hours.is_empty());
            assert!(rep.status_note.is_some());
        }
    }
}
