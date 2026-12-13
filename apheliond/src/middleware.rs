use parabola::intent::{Command, CommandResult};
use log::warn;
use std::sync::atomic::AtomicU64;

pub fn validate_command(cmd: &Command) -> Option<CommandResult> {
    match cmd {
        Command::OpenChart { name, .. } if name.trim().is_empty() => {
            warn!("Validation failed: Chart name cannot be empty.");
            Some(CommandResult::Error {
                reason: "Chart name is empty".to_string(),
            })
        }
        Command::GetCityCoordinates { name } if name.trim().is_empty() => {
            warn!("Validation failed: city name cannot be empty.");
            Some(CommandResult::Error {
                reason: "City name is empty".to_string(),
            })
        }
        Command::GetChartHouses { jd_ut, lat, lon, .. }
        | Command::GetChartAnalysis { jd_ut, lat, lon, .. }
        | Command::GetZrPeriods { jd_ut, lat, lon, .. }
            if !jd_ut.is_finite() || !lat.is_finite() || !lon.is_finite() || lat.abs() > 90.0 =>
        {
            Some(CommandResult::Error {
                reason: "Invalid coordinates or Julian Day".to_string(),
            })
        }
        _ => None,
    }
}

pub struct MetricsStore {
    pub total_commands: AtomicU64,
    pub total_execution_time_us: AtomicU64,
}

impl Default for MetricsStore {
    fn default() -> Self {
        Self::new()
    }
}

impl MetricsStore {
    pub fn new() -> Self {
        Self {
            total_commands: AtomicU64::new(0),
            total_execution_time_us: AtomicU64::new(0),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_pipeline_execution() {
        assert!(validate_command(&Command::Ping).is_none());
        let bad = Command::OpenChart {
            name: "   ".to_string(),
            datetime: "now".to_string(),
        };
        assert!(matches!(validate_command(&bad), Some(CommandResult::Error { .. })));
    }
}
