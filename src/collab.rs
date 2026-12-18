//! Collaborative sessions: one host shares a live workspace with invited guests.
//!
//! The host runs in-process and alone changes what everyone sees (the chart,
//! the moment, recording). Each guest gets their own invite, a Link token with
//! only the `session` scope, bound to this session and revoked when it ends.
//! The server stamps every guest event with the sender, so nobody can speak
//! for someone else, and guests may post only the kinds in [`GUEST_KINDS`].
//! Recording starts only when every guest who is here has said yes.
//!
//! Transport for now is Link on 127.0.0.1 (guests on this device). A WebRTC
//! relay can carry the same events later: state, never pixels.

use std::collections::BTreeMap;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

/// What a guest may post. Everything else (`session.state`, `session.recording`,
/// `session.end`) comes from the host only.
pub const GUEST_KINDS: &[&str] =
    &["session.join", "session.leave", "session.consent", "session.pointer", "session.note", "session.hand"];

const MAX_EVENTS: usize = 5_000;
const MAX_GUEST_DATA: usize = 16 * 1024;
const MAX_HOST_DATA: usize = 64 * 1024;
const MAX_GUESTS: usize = 24;
const INVITE_HOURS: f64 = 12.0;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Participant {
    pub id: String,
    pub name: String,
    pub present: bool,
    pub consents_to_recording: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SessionEvent {
    pub seq: u64,
    pub at_unix: f64,
    #[serde(rename = "type")]
    pub kind: String,
    /// The guest who sent it (token id and name); `None` for the host.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub from: Option<Participant>,
    pub data: Value,
}

#[derive(Debug)]
struct Session {
    id: String,
    title: String,
    started_unix: f64,
    root: PathBuf,
    events: Vec<SessionEvent>,
    next_seq: u64,
    recording: bool,
    guests: BTreeMap<String, Participant>,
    started_link: bool,
}

static SESSION: Mutex<Option<Session>> = Mutex::new(None);

fn lock() -> std::sync::MutexGuard<'static, Option<Session>> {
    SESSION.lock().unwrap_or_else(|e| e.into_inner())
}

fn now_unix() -> f64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}

fn journal_path(root: &Path, id: &str) -> PathBuf {
    crate::link_store::dir(root).join("sessions").join(format!("{id}.jsonl"))
}

impl Session {
    fn summary(&self, port: u16) -> Value {
        json!({
            "id": self.id,
            "title": self.title,
            "startedUnix": self.started_unix,
            "recording": self.recording,
            "port": port,
            "participants": self.guests.values().collect::<Vec<_>>(),
            "lastSeq": self.next_seq.saturating_sub(1),
        })
    }

    fn push(&mut self, kind: &str, from: Option<Participant>, data: Value) -> SessionEvent {
        let ev = SessionEvent { seq: self.next_seq, at_unix: now_unix(), kind: kind.to_string(), from, data };
        self.next_seq += 1;
        self.events.push(ev.clone());
        if self.events.len() > MAX_EVENTS {
            self.events.drain(..self.events.len() - MAX_EVENTS);
        }
        // The journal is the recording's timeline; pointer moves are too many to keep.
        if kind != "session.pointer" {
            let p = journal_path(&self.root, &self.id);
            let _ = std::fs::create_dir_all(p.parent().unwrap_or(Path::new(".")));
            if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(&p) {
                let _ = writeln!(f, "{}", serde_json::to_string(&ev).unwrap_or_default());
            }
        }
        ev
    }

    fn missing_consent(&self) -> Vec<String> {
        self.guests.values().filter(|g| g.present && !g.consents_to_recording).map(|g| g.name.clone()).collect()
    }
}

fn data_size(v: &Value) -> usize {
    serde_json::to_vec(v).map(|b| b.len()).unwrap_or(usize::MAX)
}

/// Starts a session. The caller makes sure Link is listening (`started_link`
/// says whether it started Link only for this session, so `end` can stop it).
pub fn start(root: &Path, title: &str, port: u16, started_link: bool) -> Result<Value, String> {
    let title = title.trim();
    if title.chars().count() > 80 {
        return Err("A session title is at most 80 characters".into());
    }
    let mut s = lock();
    if s.is_some() {
        return Err("A session is already running; end it first".into());
    }
    let id = hex(&*crate::vault_crypto::random_bytes::<8>()?);
    let mut session = Session {
        id,
        title: if title.is_empty() { "Session".into() } else { title.into() },
        started_unix: now_unix(),
        root: root.to_path_buf(),
        events: Vec::new(),
        next_seq: 1,
        recording: false,
        guests: BTreeMap::new(),
        started_link,
    };
    session.push("session.start", None, json!({"title": session.title}));
    let out = session.summary(port);
    *s = Some(session);
    Ok(out)
}

fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

/// Makes an invite for one person. The secret is in the returned link and is
/// never stored; the token dies when the session ends or after 12 hours.
pub fn invite(root: &Path, name: &str, port: u16) -> Result<Value, String> {
    let name = name.trim();
    if name.is_empty() || name.chars().count() > 60 {
        return Err("Give the guest a name of up to 60 characters".into());
    }
    let mut s = lock();
    let session = s.as_mut().ok_or("No session is running")?;
    if session.guests.len() >= MAX_GUESTS {
        return Err(format!("A session holds at most {MAX_GUESTS} guests"));
    }
    let (token, secret) = crate::link_api::create_session_token(root, name, &session.id, INVITE_HOURS)?;
    session.guests.insert(
        token.id.clone(),
        Participant { id: token.id.clone(), name: name.into(), present: false, consents_to_recording: false },
    );
    Ok(json!({
        "guest": session.guests[&token.id],
        "link": format!("parabola-session://127.0.0.1:{port}/{}#{secret}", session.id),
    }))
}

/// Removes one guest: revokes their invite and drops them from the session.
pub fn remove_guest(root: &Path, guest_id: &str) -> Result<Value, String> {
    let mut s = lock();
    let session = s.as_mut().ok_or("No session is running")?;
    let g = session.guests.remove(guest_id).ok_or("No such guest")?;
    crate::link_api::revoke_token(root, guest_id)?;
    session.push("session.leave", Some(Participant { present: false, ..g }), json!({"removed": true}));
    Ok(json!({"removed": true}))
}

/// Ends the session, revokes every invite and returns whether Link was started
/// only for it (the caller then stops Link).
pub fn end(root: &Path) -> Result<bool, String> {
    let mut s = lock();
    let Some(mut session) = s.take() else { return Ok(false) };
    session.push("session.end", None, json!({}));
    for id in session.guests.keys() {
        let _ = crate::link_api::revoke_token(root, id);
    }
    Ok(session.started_link)
}

/// A host event: what everyone sees (`session.state`), a note, a pointer.
pub fn host_publish(kind: &str, data: Value) -> Result<SessionEvent, String> {
    if !kind.starts_with("session.") || matches!(kind, "session.recording" | "session.end" | "session.start") {
        return Err(format!("The host cannot publish '{kind}' directly"));
    }
    if data_size(&data) > MAX_HOST_DATA {
        return Err("A session event is at most 64 KiB".into());
    }
    let mut s = lock();
    Ok(s.as_mut().ok_or("No session is running")?.push(kind, None, data))
}

/// Turns recording on or off. On needs a yes from every guest who is here.
pub fn set_recording(on: bool) -> Result<Value, String> {
    let mut s = lock();
    let session = s.as_mut().ok_or("No session is running")?;
    if on {
        let missing = session.missing_consent();
        if !missing.is_empty() {
            return Err(format!("Waiting for a yes from {}", missing.join(", ")));
        }
    }
    session.recording = on;
    session.push("session.recording", None, json!({"on": on}));
    Ok(json!({"recording": on}))
}

/// A guest event, checked and stamped with its sender.
pub fn guest_publish(token_id: &str, session_id: &str, kind: &str, data: Value) -> Result<SessionEvent, (u16, String)> {
    if !GUEST_KINDS.contains(&kind) {
        return Err((403, format!("Guests may post only {}", GUEST_KINDS.join(", "))));
    }
    if data_size(&data) > MAX_GUEST_DATA {
        return Err((413, "A guest event is at most 16 KiB".into()));
    }
    let mut s = lock();
    let session = s.as_mut().filter(|x| x.id == session_id).ok_or((410, "This session has ended".to_string()))?;
    let recording = session.recording;
    let g = session.guests.get_mut(token_id).ok_or((403, "This invite was removed".to_string()))?;
    match kind {
        "session.join" => {
            // Joining while recording counts as a yes only when the guest says so.
            let consent = data.get("consentsToRecording").and_then(Value::as_bool).unwrap_or(false);
            if recording && !consent {
                return Err((409, "This session is being recorded; join only after agreeing to it".into()));
            }
            g.present = true;
            g.consents_to_recording = consent;
        }
        "session.leave" => g.present = false,
        "session.consent" => {
            let yes = data.get("consentsToRecording").and_then(Value::as_bool).unwrap_or(false);
            g.consents_to_recording = yes;
            // Withdrawing consent stops the recording at once.
            if !yes && session.recording {
                let from = session.guests[token_id].clone();
                session.recording = false;
                session.push(kind, Some(from), data);
                return Ok(session.push("session.recording", None, json!({"on": false, "reason": "consentWithdrawn"})));
            }
        }
        _ if !g.present => return Err((409, "Join the session first".into())),
        _ => {}
    }
    let from = session.guests[token_id].clone();
    Ok(session.push(kind, Some(from), data))
}

/// Session events after `after`, for the session the token belongs to.
pub fn events_since(session_id: &str, after: u64, limit: usize) -> Option<Vec<SessionEvent>> {
    let s = lock();
    let session = s.as_ref().filter(|x| x.id == session_id)?;
    Some(session.events.iter().filter(|e| e.seq > after).take(limit).cloned().collect())
}

/// Events for the host (in-process), whatever the session id.
pub fn host_events_since(after: u64, limit: usize) -> Vec<SessionEvent> {
    lock().as_ref().map(|s| s.events.iter().filter(|e| e.seq > after).take(limit).cloned().collect()).unwrap_or_default()
}

pub fn status(port: u16) -> Value {
    lock().as_ref().map(|s| s.summary(port)).unwrap_or(Value::Null)
}

/// The session a guest token may see, with the guest's own record.
pub fn guest_view(token_id: &str, session_id: &str, port: u16) -> Option<Value> {
    let s = lock();
    let session = s.as_ref().filter(|x| x.id == session_id)?;
    let you = session.guests.get(token_id)?;
    let mut v = session.summary(port);
    v["you"] = json!(you);
    Some(v)
}

#[cfg(test)]
mod tests {
    use super::*;

    // One test: the session is a process-wide singleton.
    #[test]
    fn guests_are_stamped_limited_and_recording_needs_everyones_yes() {
        let root = std::env::temp_dir().join(format!("parabola_collab_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let _ = end(&root);
        let s = start(&root, "Class", 47_123, false).unwrap();
        let sid = s["id"].as_str().unwrap().to_string();
        let inv = invite(&root, "Ana", 47_123).unwrap();
        let link = inv["link"].as_str().unwrap();
        let secret = link.split('#').nth(1).unwrap();
        let tok = crate::link_api::authenticate(&root, secret).expect("invite authenticates");
        assert_eq!(tok.scopes, vec!["session".to_string()]);
        assert!(!crate::link_api::intent_allowed("GetCurrentSky", &tok.scopes), "an invite runs no commands");

        // Guests cannot change what everyone sees, or post before joining.
        assert_eq!(guest_publish(&tok.id, &sid, "session.state", json!({})).unwrap_err().0, 403);
        assert_eq!(guest_publish(&tok.id, &sid, "session.note", json!({"text": "hi"})).unwrap_err().0, 409);
        let joined = guest_publish(&tok.id, &sid, "session.join", json!({"name": "Mallory"})).unwrap();
        assert_eq!(joined.from.as_ref().unwrap().name, "Ana", "the server names the sender, not the guest");

        // Recording waits for Ana's yes, and stops when she withdraws it.
        assert!(set_recording(true).unwrap_err().contains("Ana"));
        guest_publish(&tok.id, &sid, "session.consent", json!({"consentsToRecording": true})).unwrap();
        set_recording(true).unwrap();
        let stop = guest_publish(&tok.id, &sid, "session.consent", json!({"consentsToRecording": false})).unwrap();
        assert_eq!((stop.kind.as_str(), stop.data["on"].as_bool()), ("session.recording", Some(false)));

        // Over HTTP the invite reaches its session and nothing else.
        let port = crate::link_api::start_on(root.clone(), 0, vec![]).unwrap();
        let get = |path: &str| {
            use std::io::{Read, Write};
            let mut c = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
            write!(c, "GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nAuthorization: Bearer {secret}\r\n\r\n").unwrap();
            let mut out = String::new();
            let _ = c.read_to_string(&mut out);
            (out.get(9..12).and_then(|x| x.parse::<u16>().ok()).unwrap_or(0), out)
        };
        let (code, body) = get("/v1/session");
        assert!(code == 200 && body.contains("\"you\"") && body.contains("Ana"), "{body}");
        for path in ["/v1/series", "/v1/journal", "/v1/events", "/v1/me", "/v1/alerts"] {
            assert_eq!(get(path).0, 404, "{path}");
        }

        // Ending revokes the invite.
        end(&root).unwrap();
        assert!(crate::link_api::authenticate(&root, secret).is_none());
        assert_eq!(guest_publish(&tok.id, &sid, "session.note", json!({})).unwrap_err().0, 410);
        let _ = std::fs::remove_dir_all(&root);
    }
}
