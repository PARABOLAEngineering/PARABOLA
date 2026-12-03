use parabola::intent::{Command, CommandResult, Event, execute_command_core};
use crate::state::StateManager;
use crate::now_engine::NowEngine;
use crate::middleware::{MetricsStore, validate_command};
use std::sync::{Arc, Mutex};
use std::sync::atomic::Ordering;
use std::time::Instant;
use log::{info, error};
use tokio::sync::broadcast::{Sender, Receiver, channel};

pub struct Dispatcher {
    pub state_manager: Arc<Mutex<StateManager>>,
    event_sender: Sender<Event>,
    metrics_store: Arc<MetricsStore>,
    now_engine: Arc<NowEngine>,
}

impl Dispatcher {
    pub fn new(state_manager: Arc<Mutex<StateManager>>, now_engine: Arc<NowEngine>) -> (Self, Receiver<Event>) {
        let (tx, rx) = channel(100);
        let dispatcher = Self {
            state_manager,
            event_sender: tx,
            metrics_store: Arc::new(MetricsStore::new()),
            now_engine,
        };
        (dispatcher, rx)
    }

    pub fn subscribe(&self) -> Receiver<Event> {
        self.event_sender.subscribe()
    }

    pub fn event_sender(&self) -> Sender<Event> {
        self.event_sender.clone()
    }

    pub fn dispatch(&self, command: Command) -> CommandResult {
        info!("Executing Command: {}", parabola::runtime::redact_debug(&format!("{:?}", command)));
        let start = Instant::now();
        let result = validate_command(&command).unwrap_or_else(|| self.execute_command(&command));
        let duration_us = start.elapsed().as_micros() as u64;
        self.metrics_store.total_commands.fetch_add(1, Ordering::Relaxed);
        self.metrics_store
            .total_execution_time_us
            .fetch_add(duration_us, Ordering::Relaxed);
        info!("Duration: {} µs", duration_us);
        log::debug!("Command Result: {}", parabola::runtime::redact_debug(&format!("{:?}", result)));
        result
    }

    fn execute_command(&self, command: &Command) -> CommandResult {
        use parabola::runtime::{ExecCtx, OperationType, Status};
        let ctx = ExecCtx::root(OperationType::Intent(std::sync::Arc::new(parabola::intent::Intent::Command(command.clone()))));

        let result = match command {
            Command::OpenChart { name, datetime: _ } => {
                let mut sm = self.state_manager.lock().unwrap();
                sm.current_state.last_opened_chart = Some(name.clone());

                if let Err(e) = sm.save() {
                    error!("Failed to save state: {}", e);
                    CommandResult::Error { reason: "Failed to persist state".to_string() }
                } else {
                    let _ = self.event_sender.send(Event::ChartOpened { name: name.clone() });
                    CommandResult::Success { message: format!("Opened chart {}", name) }
                }
            }

            Command::GetCurrentSky => {
                let sky = self.now_engine.current_sky.read().unwrap_or_else(|e| e.into_inner());
                CommandResult::CurrentSky {
                    timestamp: sky.timestamp,
                    summary: sky.summary.clone(),
                }
            }

            Command::SubscribeEvents => {
                CommandResult::Success { message: "Subscribed to events stream".to_string() }
            }

            Command::GetDiagnostics => {
                let cmds = self.metrics_store.total_commands.load(Ordering::Relaxed);
                let time = self.metrics_store.total_execution_time_us.load(Ordering::Relaxed);
                let avg = if cmds > 0 { time / cmds } else { 0 };

                let recent = parabola::runtime::get_flight_record_summary();
                let recent_errors = recent.iter().filter(|e| e.status.starts_with("Error")).count();

                let mut map = std::collections::HashMap::new();
                map.insert("mode".to_string(), "daemon".to_string());
                map.insert("ephemeris_source".to_string(), parabola::analysis::detect_ephemeris_source());
                map.insert("swe_version".to_string(), parabola::analysis::swe_version_string());
                map.insert("cities_loaded".to_string(), parabola::location::LOCATIONS_DB.count.to_string());
                map.insert("total_commands".to_string(), cmds.to_string());
                map.insert("total_execution_time_us".to_string(), time.to_string());
                map.insert("avg_execution_time_us".to_string(), avg.to_string());
                map.insert("active_subscribers".to_string(), self.event_sender.receiver_count().to_string());
                map.insert("flight_record_entries".to_string(), recent.len().to_string());
                map.insert("flight_record_recent_errors".to_string(), recent_errors.to_string());

                CommandResult::Diagnostics { metrics: map }
            }

            Command::Shutdown => {
                info!("Shutdown command executing.");
                let _ = self.event_sender.send(Event::DaemonSleeping);
                CommandResult::Success { message: "Shutting down...".to_string() }
            }

            // All pure computation, lookup, and flight-recorder commands share one
            // implementation with the FFI & CLI intent bus.
            other => execute_command_core(other),
        };

        let status = match &result {
            CommandResult::Error { reason } => Status::Error(reason.clone()),
            _ => Status::Ok,
        };
        ctx.record(status);

        result
    }
}
