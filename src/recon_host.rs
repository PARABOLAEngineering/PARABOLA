//! The Recon native-messaging host: runs browser-extension messages as intents,
//! through the Aphelion daemon when it is up, else in-process. Split from
//! `recon` so that module stays below the intent dispatcher.
//!
//! IMPORTANT: While `run_native_messaging_host()` is active, `stdout` is strictly
//! reserved for 4-byte little-endian length-prefixed JSON frames per the WebExtensions
//! Native Messaging specification. Never write debug output to `stdout`.

use std::io;
#[cfg(unix)]
use std::io::Write;
use std::path::Path;

use serde_json::{Value, json};

use crate::cases::resolve_vault_cases_dir;
use crate::intent::{Command, CommandResult, execute_command_core, parse_intent_string};
#[cfg(unix)]
use crate::intent::{Intent, IntentResult};
#[cfg(unix)]
use crate::recon::apheliond_socket_path;
use crate::recon::{
    RECON_FIREFOX_EXT_ID, discover_parabola_gui_binary, is_apheliond_available, read_framed_message,
    recon_host_status, write_framed_message,
};

#[cfg(unix)]
fn try_dispatch_via_apheliond(cmd: &Command) -> Option<CommandResult> {
    use std::io::{BufRead, BufReader};
    use std::os::unix::net::UnixStream;
    use std::time::Duration;

    let mut stream = UnixStream::connect(apheliond_socket_path()).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(2)));
    let payload = serde_json::to_string(&Intent::Command(cmd.clone())).ok()?;
    stream.write_all(payload.as_bytes()).ok()?;
    stream.write_all(b"\n").ok()?;
    stream.flush().ok()?;

    let mut line = String::new();
    let mut reader = BufReader::new(stream);
    reader.read_line(&mut line).ok()?;
    match serde_json::from_str::<IntentResult>(line.trim()).ok()? {
        IntentResult::CommandResult(res) => Some(res),
        IntentResult::Error { reason } => Some(CommandResult::Error { reason }),
    }
}

#[cfg(not(unix))]
fn try_dispatch_via_apheliond(_cmd: &Command) -> Option<CommandResult> {
    None
}

fn dispatch_intent_to_bus(cmd: &Command) -> CommandResult {
    try_dispatch_via_apheliond(cmd).unwrap_or_else(|| execute_command_core(cmd))
}

fn parse_command_value(val: &Value) -> Result<Command, String> {
    if let Some(s) = val.as_str() {
        return parse_intent_string(s);
    }
    if let Some(obj) = val.as_object() {
        if let Some(cmd_val) = obj.get("Command") {
            return serde_json::from_value::<Command>(cmd_val.clone()).map_err(|e| e.to_string());
        }
    }
    serde_json::from_value::<Command>(val.clone()).map_err(|e| e.to_string())
}

pub fn handle_native_message_json(raw: &str) -> String {
    let val: Value = match serde_json::from_str(raw.trim()) {
        Ok(v) => v,
        Err(e) => {
            return serde_json::to_string(&json!({
                "ok": false,
                "error": format!("Invalid JSON message: {e}")
            }))
            .unwrap_or_else(|_| "{\"ok\":false}".to_string());
        }
    };

    let op = val
        .get("op")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .unwrap_or("");

    if op.eq_ignore_ascii_case("ping") {
        return serde_json::to_string(&json!({
            "ok": true,
            "protocol": "parabola-recon-v1",
            "version": env!("CARGO_PKG_VERSION"),
            "daemonAvailable": is_apheliond_available(),
            "vaultDir": resolve_vault_cases_dir()
                .parent()
                .unwrap_or_else(|| Path::new("."))
                .to_string_lossy(),
            "guiBinary": discover_parabola_gui_binary().map(|p| p.to_string_lossy().to_string()),
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string());
    }

    if op.eq_ignore_ascii_case("status") {
        let status = recon_host_status(&[], RECON_FIREFOX_EXT_ID, None);
        return serde_json::to_string(&json!({
            "ok": true,
            "status": status,
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string());
    }

    let intent_val = if op.eq_ignore_ascii_case("intent") {
        val.get("intent").cloned().unwrap_or(Value::Null)
    } else if val.get("intent").is_some() {
        val.get("intent").cloned().unwrap_or(Value::Null)
    } else {
        val
    };

    let cmd = match parse_command_value(&intent_val) {
        Ok(c) => c,
        Err(reason) => {
            return serde_json::to_string(&json!({
                "ok": false,
                "error": format!("Invalid Intent command: {reason}")
            }))
            .unwrap_or_else(|_| "{\"ok\":false}".to_string());
        }
    };

    // The browser extension never manages API tokens, rules or the local server.
    if matches!(cmd, Command::Link { .. }) {
        return serde_json::to_string(&json!({"ok": false, "error": "PARABOLA Link is managed in the app only"}))
            .unwrap_or_else(|_| "{\"ok\":false}".to_string());
    }
    let res = dispatch_intent_to_bus(&cmd);
    match res {
        CommandResult::Error { reason } => serde_json::to_string(&json!({
            "ok": false,
            "error": reason,
            "result": { "Error": { "reason": reason } },
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string()),
        other => serde_json::to_string(&json!({
            "ok": true,
            "result": other,
        }))
        .unwrap_or_else(|_| "{\"ok\":false}".to_string()),
    }
}

pub fn run_native_messaging_host() -> Result<(), String> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut reader = stdin.lock();
    let mut writer = stdout.lock();

    while let Some(raw_msg) = read_framed_message(&mut reader)? {
        if raw_msg.trim().is_empty() {
            continue;
        }
        let reply = handle_native_message_json(&raw_msg);
        write_framed_message(&mut writer, &reply)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn native_messaging_binary_framing_roundtrip_and_ping() {
        let req_json = r#"{"op":"ping"}"#;
        let mut wire = Vec::new();
        write_framed_message(&mut wire, req_json).unwrap();
        assert_eq!(&wire[..4], &(req_json.len() as u32).to_le_bytes());

        let mut cur = Cursor::new(wire);
        let decoded = read_framed_message(&mut cur).unwrap().unwrap();
        assert_eq!(decoded, req_json);
        assert!(read_framed_message(&mut cur).unwrap().is_none());

        let reply_str = handle_native_message_json(&decoded);
        let reply: Value = serde_json::from_str(&reply_str).unwrap();
        assert_eq!(reply["ok"], true);
        assert_eq!(reply["protocol"], "parabola-recon-v1");
    }
}
