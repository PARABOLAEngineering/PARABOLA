use serde::{Deserialize, Serialize};

/// High-level system error categories.
/// These are *semantic*, not low-level Rust errors.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum ParabolaErrorKind {
    MissingField,
    MissingBirthTime,
    MissingLocation,
    MissingLots,
    MissingHouses,
    MissingChartData,
    CorruptedCaseFile,
    IoError,
    CalculationError,
    UpstreamBug,
}

/// The full error object PARABOLA uses across all surfaces.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ParabolaError {
    pub kind: ParabolaErrorKind,
    pub message: String,        // Human-facing
    pub detail: Option<String>, // Developer-facing (optional)
    pub hint: Option<String>,   // What user should do (if applicable)
}

impl ParabolaError {
    pub fn new(kind: ParabolaErrorKind, msg: &str) -> Self {
        Self {
            kind,
            message: msg.to_string(),
            detail: None,
            hint: None,
        }
    }

    pub fn with_detail(mut self, d: &str) -> Self {
        self.detail = Some(d.to_string());
        self
    }
}

/// Result type used by CLI *and* GUI (cross-platform).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub enum RecoveryResult<T> {
    /// Everything succeeded normally
    Success(T),

    /// The system silently repaired something and succeeded
    Recovered { data: T, note: String },

    /// The system needs user input to proceed
    NeedsUserInput(UserPrompt),

    /// The system cannot continue
    Fatal(ParabolaError),
}

#[cfg(feature = "cli")]
pub(crate) fn cli_err(msg: impl Into<String>) -> RecoveryResult<()> {
    RecoveryResult::Fatal(ParabolaError::new(
        ParabolaErrorKind::CalculationError,
        &msg.into(),
    ))
}

#[cfg(feature = "cli")]
pub(crate) fn io_err(msg: impl Into<String>) -> RecoveryResult<()> {
    RecoveryResult::Fatal(ParabolaError::new(
        ParabolaErrorKind::IoError,
        &msg.into(),
    ))
}

#[cfg(feature = "cli")]
pub(crate) fn print_json_or<T: Serialize>(json: bool, val: &T, render: impl FnOnce(&T)) {
    if json {
        println!("{}", serde_json::to_string_pretty(val).unwrap_or_default());
    } else {
        render(val);
    }
}

#[macro_export]
macro_rules! cli_dispatch {
    ($cmd:expr, $pat:pat => $body:expr, $unexp:expr $(,)?) => {
        $crate::cli_dispatch!(
            $cmd,
            $crate::error::ParabolaErrorKind::CalculationError,
            $pat => $body,
            $unexp
        )
    };
    ($cmd:expr, $err_kind:expr, $pat:pat => $body:expr, $unexp:expr $(,)?) => {
        match $crate::intent::dispatch_intent_traced($cmd) {
            $pat => {
                $body;
                $crate::error::RecoveryResult::Success(())
            }
            $crate::intent::CommandResult::Error { reason } => {
                $crate::error::RecoveryResult::Fatal($crate::error::ParabolaError::new(
                    $err_kind,
                    &reason,
                ))
            }
            _ => $crate::error::cli_err($unexp),
        }
    };
}

/// When a function needs more data from a user (CLI or GUI), it returns this.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserPrompt {
    pub prompt: String,
    pub expected_format: Option<String>,
    pub retry_action: String, // string describing what should happen after input
}
