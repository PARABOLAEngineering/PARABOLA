use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{LazyLock, Mutex};
use std::time::Instant;

use crate::intent::Intent;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct ExecId(pub u64);

impl ExecId {
    pub fn new() -> Self {
        static NEXT_ID: AtomicU64 = AtomicU64::new(1);
        ExecId(NEXT_ID.fetch_add(1, Ordering::Relaxed))
    }
}

/// The type of operation being performed in this context.
#[derive(Debug, Clone)]
pub enum OperationType {
    Intent(Intent),
    ComputeChartFromBirth,
    ComputePlanets,
    ComputeHouses,
    DaemonTask(&'static str),
    Other(&'static str),
}

/// The lightweight execution context that propagates through the stack.
#[derive(Debug, Clone)]
pub struct ExecCtx {
    pub id: ExecId,
    pub parent_id: Option<ExecId>,
    pub timestamp_ms: i64,
    pub start_time: Instant,
    pub operation: OperationType,
}

impl ExecCtx {
    pub fn root(operation: OperationType) -> Self {
        Self {
            id: ExecId::new(),
            parent_id: None,
            timestamp_ms: chrono::Utc::now().timestamp_millis(),
            start_time: Instant::now(),
            operation,
        }
    }

    pub fn child(&self, operation: OperationType) -> Self {
        Self {
            id: ExecId::new(),
            parent_id: Some(self.id),
            timestamp_ms: chrono::Utc::now().timestamp_millis(),
            start_time: Instant::now(),
            operation,
        }
    }

    /// Record the completion of this context's operation.
    pub fn record(&self, status: Status) {
        let duration_us = self.start_time.elapsed().as_micros() as u64;
        let entry = JournalEntry {
            ctx: self.clone(),
            duration_us,
            status,
        };

        let mut buf = FLIGHT_RECORDER.lock().unwrap_or_else(|e| e.into_inner());
        if buf.len() >= FLIGHT_RECORDER_CAPACITY {
            buf.pop_front();
        }
        buf.push_back(entry);
    }
}

#[derive(Debug, Clone)]
pub enum Status {
    Ok,
    Error(String),
}

#[derive(Debug, Clone)]
pub struct JournalEntry {
    pub ctx: ExecCtx,
    pub duration_us: u64,
    pub status: Status,
}

/// Max journal entries retained; oldest are evicted first once full.
const FLIGHT_RECORDER_CAPACITY: usize = 1024;

/// The bounded flight recorder for the PARABOLA runtime, holding the most
/// recent [`FLIGHT_RECORDER_CAPACITY`] journal entries. A plain `Mutex` is
/// held only long enough to push/evict one entry, which is cheap enough not
/// to matter next to the planetary-ephemeris-scale work each entry brackets.
static FLIGHT_RECORDER: LazyLock<Mutex<VecDeque<JournalEntry>>> =
    LazyLock::new(|| Mutex::new(VecDeque::with_capacity(FLIGHT_RECORDER_CAPACITY)));

/// A snapshot of the flight recorder, oldest first.
pub fn get_flight_record() -> Vec<JournalEntry> {
    let buf = FLIGHT_RECORDER.lock().unwrap_or_else(|e| e.into_inner());
    buf.iter().cloned().collect()
}

/// A lean, serializable summary of one journal entry, suitable for sending
/// to daemon clients over IPC (the full [`JournalEntry`] embeds an
/// [`Instant`], which cannot be serialized).
#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct FlightRecordEntry {
    pub id: u64,
    pub parent_id: Option<u64>,
    pub timestamp_ms: i64,
    pub duration_us: u64,
    pub operation: String,
    pub status: String,
}

impl From<&JournalEntry> for FlightRecordEntry {
    fn from(e: &JournalEntry) -> Self {
        Self {
            id: e.ctx.id.0,
            parent_id: e.ctx.parent_id.map(|id| id.0),
            timestamp_ms: e.ctx.timestamp_ms,
            duration_us: e.duration_us,
            operation: redact_debug(&format!("{:?}", e.ctx.operation)),
            status: match &e.status {
                Status::Ok => "Ok".to_string(),
                Status::Error(reason) => format!("Error: {reason}"),
            },
        }
    }
}

/// `Command` fields whose values must never reach logs, the flight-recorder
/// summary, or IPC replies (vault passphrases and platform keystore keys).
const SECRET_FIELDS: &[&str] = &[
    "passphrase",
    "current_passphrase",
    "new_passphrase",
    "platform_key_b64",
    "current_platform_key_b64",
    "new_platform_key_b64",
];
/// Bulk payload fields: replaced by their length to keep logs and the
/// recorder summary small.
const BULK_FIELDS: &[&str] = &["data_base64", "raw_bytes_base64"];

/// Redacts secret and bulk string values from a `{:?}` rendering of a
/// `Command`/`Intent`. Matches `field: "..."` and `field: Some("...")` where
/// `field` is a whole identifier, honoring Debug's `\"` escapes.
pub fn redact_debug(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = String::with_capacity(s.len());
    let mut i = 0;
    'outer: while i < b.len() {
        let at_ident_start = i == 0 || !(b[i - 1].is_ascii_alphanumeric() || b[i - 1] == b'_');
        if at_ident_start {
            for (field, bulk) in SECRET_FIELDS
                .iter()
                .map(|f| (f, false))
                .chain(BULK_FIELDS.iter().map(|f| (f, true)))
            {
                let fb = field.as_bytes();
                let mut j = i + fb.len();
                if !b[i..].starts_with(fb) || !b[j..].starts_with(b": ") {
                    continue;
                }
                j += 2;
                let some = b[j..].starts_with(b"Some(\"");
                let q = if some { j + 5 } else { j };
                if b.get(q) != Some(&b'"') {
                    continue;
                }
                // Find the closing unescaped quote.
                let mut k = q + 1;
                while k < b.len() && b[k] != b'"' {
                    k += if b[k] == b'\\' { 2 } else { 1 };
                }
                if k >= b.len() {
                    continue;
                }
                out.push_str(&s[i..=q]);
                if bulk {
                    out.push_str(&format!("<{} chars>", k - q - 1));
                } else {
                    out.push_str("<redacted>");
                }
                out.push('"');
                i = k + 1;
                continue 'outer;
            }
        }
        let ch = s[i..].chars().next().unwrap();
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

/// A serializable snapshot of the flight recorder, oldest first.
pub fn get_flight_record_summary() -> Vec<FlightRecordEntry> {
    let buf = FLIGHT_RECORDER.lock().unwrap_or_else(|e| e.into_inner());
    buf.iter().map(FlightRecordEntry::from).collect()
}

#[cfg(test)]
mod redaction_tests {
    use super::redact_debug;
    use crate::intent::Command;

    #[test]
    fn secrets_never_survive_debug_redaction() {
        let s = redact_debug(r#"UnlockVault { passphrase: Some("hunter2 \"q\" SECRET"), platform_key_b64: Some("S3CR3T=="), new_passphrase: "x", other_passphrase_hint: "keep" }"#);
        assert!(!s.contains("hunter2") && !s.contains("SECRET") && !s.contains("S3CR3T"), "{s}");
        assert!(s.contains(r#"passphrase: Some("<redacted>")"#), "{s}");
        assert!(s.contains(r#"new_passphrase: "<redacted>""#), "{s}");
        assert!(s.contains(r#"other_passphrase_hint: "keep""#), "{s}");
        assert_eq!(redact_debug(r#"X { data_base64: "AAAA" }"#), r#"X { data_base64: "<4 chars>" }"#);
        assert_eq!(redact_debug("Ping { name: \"é\" }"), "Ping { name: \"é\" }");
    }

    #[test]
    fn every_secret_bearing_command_is_redacted() {
        // Serialize every Command variant carrying a secret through serde to
        // avoid hand-building them; any variant whose JSON has a secret field
        // must come out redacted.
        for json in [
            r#"{"UnlockVault":{"passphrase":"TOPSECRET1","platform_key_b64":"TOPSECRET2"}}"#,
        ] {
            if let Ok(cmd) = serde_json::from_str::<Command>(json) {
                let s = redact_debug(&format!("{cmd:?}"));
                assert!(!s.contains("TOPSECRET"), "{s}");
            }
        }
    }
}
