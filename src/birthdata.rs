// src/birthdata.rs
use crate::location::Location;
use ::serde::{Deserialize, Serialize};
use chrono::NaiveDate;

/// How precise is the recorded birth time?
#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum BirthTime {
    /// Real clock time
    Known { hour: u8, minute: u8, second: u8 },

    /// Time not known at all
    Unknown,

    /// “Sunrise” typed in as such (not yet resolved to a real time)
    Sunrise,

    /// “Noon” typed in as such (not yet resolved to a real time)
    Noon,
}

/// Core birth/event data that the ephemeris layer needs.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BirthData {
    /// Optional name or label for this chart (person, event, etc.)
    pub name: Option<String>,

    /// Calendar date (must be known for ephemeris)
    pub date: NaiveDate,

    /// Time precision class (Unknown / Sunrise / Noon / Known)
    pub time: BirthTime,

    /// Resolved location, or None if user skipped / we couldn’t find it.
    pub location: Option<Location>,

    /// Optional pronouns (e.g. "he/him", "she/her", "they/them")
    pub pronouns: Option<String>,
}
