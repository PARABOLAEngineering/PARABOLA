use tokio::net::{UnixListener, UnixStream};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use std::path::Path;
use std::fs;
use std::sync::Arc;
use log::{info, error};
use anyhow::Result;

use parabola::intent::{
    Intent, IntentResult, Command, parse_ipc_text_intent, serialize_intent_json,
    serialize_intent_result_json,
};
use crate::dispatcher::Dispatcher;

pub struct IpcServer {
    socket_path: String,
    dispatcher: Arc<Dispatcher>,
}

impl IpcServer {
    pub fn new(socket_path: &str, dispatcher: Arc<Dispatcher>) -> Self {
        Self {
            socket_path: socket_path.to_string(),
            dispatcher,
        }
    }

    pub async fn start(&self) -> Result<()> {
        let path = Path::new(&self.socket_path);

        if path.exists() {
            fs::remove_file(path)?;
        }

        let listener = UnixListener::bind(path)?;
        // Owner-only: other local users must not drive the daemon.
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
        }
        info!("IPC Server listening on {}", self.socket_path);

        loop {
            match listener.accept().await {
                Ok((stream, _)) => {
                    let dispatcher = Arc::clone(&self.dispatcher);
                    tokio::spawn(async move {
                        if let Err(e) = handle_client(stream, dispatcher).await {
                            error!("Error handling client: {}", e);
                        }
                    });
                }
                Err(err) => {
                    error!("Connection failed: {}", err);
                }
            }
        }
    }
}

/// Intents are small commands; anything bigger is a bug or an attack.
const MAX_INTENT_BYTES: usize = 4 * 1024 * 1024;

enum WireFormat {
    MessagePack,
    JsonText,
}

fn is_rmp_unexpected_eof(err: &rmp_serde::decode::Error) -> bool {
    match err {
        rmp_serde::decode::Error::InvalidMarkerRead(e) => {
            e.kind() == std::io::ErrorKind::UnexpectedEof
        }
        rmp_serde::decode::Error::InvalidDataRead(e) => {
            e.kind() == std::io::ErrorKind::UnexpectedEof
        }
        _ => false,
    }
}

fn detect_ascii_intent(buf: &[u8]) -> bool {
    for &b in buf {
        if b.is_ascii_whitespace() {
            continue;
        }
        return b == b'{' || b == b'"' || b.is_ascii_alphabetic();
    }
    false
}

async fn read_intent_frame(stream: &mut UnixStream) -> Result<Option<(Intent, WireFormat)>> {
    let mut buf = Vec::with_capacity(4096);
    let mut chunk = [0u8; 4096];

    loop {
        let n = stream.read(&mut chunk).await?;
        if n == 0 {
            if buf.is_empty() {
                return Ok(None);
            }
            if detect_ascii_intent(&buf) {
                let text = String::from_utf8_lossy(&buf);
                let intent = parse_ipc_text_intent(&text)
                    .map_err(|e| anyhow::anyhow!("Invalid text/JSON intent: {e}"))?;
                return Ok(Some((intent, WireFormat::JsonText)));
            } else {
                let intent: Intent = rmp_serde::from_slice(&buf)?;
                return Ok(Some((intent, WireFormat::MessagePack)));
            }
        }

        buf.extend_from_slice(&chunk[..n]);
        if buf.len() > MAX_INTENT_BYTES {
            anyhow::bail!("Intent frame exceeds {MAX_INTENT_BYTES} bytes");
        }

        if detect_ascii_intent(&buf) {
            let text = String::from_utf8_lossy(&buf);
            let has_newline = text.ends_with('\n');
            let trimmed = text.trim();
            if has_newline || ((trimmed.starts_with('{') || trimmed.starts_with('"')) && parse_ipc_text_intent(trimmed).is_ok()) {
                let intent = parse_ipc_text_intent(trimmed)
                    .map_err(|e| anyhow::anyhow!("Invalid text/JSON intent: {e}"))?;
                return Ok(Some((intent, WireFormat::JsonText)));
            }
        } else {
            match rmp_serde::from_slice::<Intent>(&buf) {
                Ok(intent) => return Ok(Some((intent, WireFormat::MessagePack))),
                Err(e) if is_rmp_unexpected_eof(&e) => continue,
                Err(e) => return Err(e.into()),
            }
        }
    }
}

async fn write_intent_event(
    stream: &mut UnixStream,
    event: parabola::intent::Event,
    format: &WireFormat,
) -> std::io::Result<()> {
    let event_intent = Intent::Event(event);
    let data = match format {
        WireFormat::MessagePack => rmp_serde::to_vec(&event_intent)
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?,
        WireFormat::JsonText => {
            let mut json = serialize_intent_json(&event_intent)
                .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
            json.push('\n');
            json.into_bytes()
        }
    };
    stream.write_all(&data).await
}

async fn write_intent_result(
    stream: &mut UnixStream,
    res: &IntentResult,
    format: &WireFormat,
) -> Result<()> {
    match format {
        WireFormat::MessagePack => {
            let data = rmp_serde::to_vec(res)?;
            stream.write_all(&data).await?;
        }
        WireFormat::JsonText => {
            let mut json = serialize_intent_result_json(res)
                .map_err(|e| anyhow::anyhow!("Failed to serialize JSON result: {e}"))?;
            json.push('\n');
            stream.write_all(json.as_bytes()).await?;
        }
    }
    Ok(())
}

async fn handle_client(mut stream: UnixStream, dispatcher: Arc<Dispatcher>) -> Result<()> {
    let (intent, format) = match read_intent_frame(&mut stream).await {
        Ok(Some(v)) => v,
        Ok(None) => return Ok(()),
        Err(e) => {
            error!("Failed to deserialize Intent: {}", e);
            let err_res = IntentResult::Error {
                reason: format!("Invalid Intent format: {e}"),
            };
            // Default to MessagePack error response if unknown; read error could be either.
            let data = rmp_serde::to_vec(&err_res)?;
            let _ = stream.write_all(&data).await;
            return Ok(());
        }
    };

    match intent {
        Intent::Command(cmd) => {
            let is_shutdown = matches!(cmd, Command::Shutdown);
            let is_subscribe = matches!(cmd, Command::SubscribeEvents);

            let result = dispatcher.dispatch(cmd);
            write_intent_result(&mut stream, &IntentResult::CommandResult(result), &format).await?;

            if is_shutdown {
                info!("Shutdown requested, terminating process");
                std::process::exit(0);
            }

            if is_subscribe {
                info!("Client subscribed to events. Entering stream loop.");
                let mut rx = dispatcher.subscribe();
                loop {
                    match rx.recv().await {
                        Ok(event) => {
                            if let Err(e) = write_intent_event(&mut stream, event, &format).await {
                                info!("Subscriber disconnected: {}", e);
                                break;
                            }
                        }
                        Err(tokio::sync::broadcast::error::RecvError::Lagged(skipped)) => {
                            log::warn!("Subscriber lagged by {} event(s); continuing", skipped);
                        }
                        Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                    }
                }
            }
        }
        Intent::Event(_) => {
            error!("Received an Event over IPC, expecting a Command.");
            let err_res = IntentResult::Error {
                reason: "Cannot process incoming Event".to_string(),
            };
            write_intent_result(&mut stream, &err_res, &format).await?;
        }
    }

    Ok(())
}
