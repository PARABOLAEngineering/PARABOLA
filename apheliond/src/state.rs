use serde::{Deserialize, Serialize};
use std::path::PathBuf;
use std::fs;
use anyhow::{Result, Context};
use std::io::Write;

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct DaemonState {
    pub last_opened_chart: Option<String>,
    pub active_location: Option<String>,
    // Add more state fields here as needed
}

pub struct StateManager {
    state_file: PathBuf,
    pub current_state: DaemonState,
}

impl StateManager {
    pub fn new() -> Result<Self> {
        // Resolve the config directory, e.g., ~/.config/parabola/
        let config_dir = parabola::codec::user_config_dir()
            .unwrap_or_else(|| PathBuf::from("."))
            .join("parabola");

        if !config_dir.exists() {
            fs::create_dir_all(&config_dir).context("Failed to create config directory")?;
        }

        let state_file = config_dir.join("apheliond_state.msgpack");
        
        let current_state = if state_file.exists() {
            let data = fs::read(&state_file)?;
            rmp_serde::from_slice(&data).unwrap_or_default()
        } else {
            DaemonState::default()
        };

        Ok(Self {
            state_file,
            current_state,
        })
    }

    pub fn save(&self) -> Result<()> {
        let temp_file = self.state_file.with_extension("tmp");
        
        // Serialize to msgpack
        let data = rmp_serde::to_vec(&self.current_state)?;
        
        // Write atomically
        let mut file = fs::File::create(&temp_file)?;
        file.write_all(&data)?;
        file.sync_all()?; // Ensure flushed to disk
        
        // Rename over the old file
        fs::rename(temp_file, &self.state_file)?;
        Ok(())
    }
}
