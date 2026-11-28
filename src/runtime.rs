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
            operation: format!("{:?}", e.ctx.operation),
            status: match &e.status {
                Status::Ok => "Ok".to_string(),
                Status::Error(reason) => format!("Error: {reason}"),
            },
        }
    }
}

/// A serializable snapshot of the flight recorder, oldest first.
pub fn get_flight_record_summary() -> Vec<FlightRecordEntry> {
    let buf = FLIGHT_RECORDER.lock().unwrap_or_else(|e| e.into_inner());
    buf.iter().map(FlightRecordEntry::from).collect()
}
