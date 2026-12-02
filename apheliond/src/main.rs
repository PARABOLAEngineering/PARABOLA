use clap::Parser;
use std::sync::{Arc, Mutex};
use log::{info, error};
use anyhow::Result;

use apheliond::state;
use apheliond::dispatcher;
#[cfg(unix)]
use apheliond::ipc;
use apheliond::now_engine;
use apheliond::scheduler;

#[derive(Parser, Debug)]
#[command(author, version, about, long_about = None)]
struct Args {
    /// Enable verbose logging for debugging
    #[arg(short, long)]
    verbose: bool,
}

#[tokio::main]
async fn main() -> Result<()> {
    let args = Args::parse();
    
    // Configure logging based on verbose flag
    let log_level = if args.verbose { "debug" } else { "info" };
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or(log_level)).init();

    info!("Starting apheliond...");

    // 1. Initialize State Manager
    parabola::ensure_ephe_blob_mounted();
    let state_manager = match state::StateManager::new() {
        Ok(sm) => Arc::new(Mutex::new(sm)),
        Err(e) => {
            error!("Failed to initialize state manager: {}", e);
            return Err(e);
        }
    };

    // 2. Initialize Now Engine, priming it synchronously so the first
    // GetCurrentSky request (which may arrive before the scheduler's first
    // tick) reflects real ephemeris data instead of the "Initializing..."
    // placeholder.
    let now_engine = Arc::new(now_engine::NowEngine::new());
    now_engine.update().await;

    // 3. Initialize Dispatcher and Event Bus
    let (dispatcher, event_rx) = dispatcher::Dispatcher::new(state_manager.clone(), now_engine.clone());
    let dispatcher = Arc::new(dispatcher);

    // Start a background task to consume the default event_rx so it doesn't fill up
    // Future subscribers will create their own receivers.
    let mut default_rx = event_rx;
    tokio::spawn(async move {
        while let Ok(event) = default_rx.recv().await {
            log::debug!("Event Bus internal receiver logged: {:?}", event);
        }
    });

    // 4. Start the Scheduler, which periodically refreshes the Now Engine.
    let sched = scheduler::Scheduler::new(now_engine.clone(), dispatcher.event_sender());

    // Spawn scheduler in background task
    tokio::spawn(async move {
        sched.start().await;
    });

    // 5. Start IPC Server

    #[cfg(unix)]
    {
        let socket_path = parabola::recon::apheliond_socket_path();
        let server = ipc::IpcServer::new(&socket_path.to_string_lossy(), dispatcher.clone());

        info!("Daemon initialized successfully.");
        server.start().await?;
    }
    #[cfg(not(unix))]
    anyhow::bail!("apheliond serves a Unix-domain socket and is not available on this OS; the app runs the core in-process");

    Ok(())
}
