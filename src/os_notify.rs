//! Native desktop notifications for the CLI (`parabola notify check --notify`,
//! `parabola patterns alerts --notify`), so a headless or cron-driven PARABOLA
//! raises the same OS alerts the GUI does.
//!
//! * Linux: freedesktop `org.freedesktop.Notifications` over `gdbus`, falling
//!   back to `notify-send`.
//! * macOS: `osascript` (text passed as `argv`, so no escaping can break it).
//! * Windows: a toast via Windows PowerShell's WinRT projection. It is posted
//!   under PARABOLA's AppUserModelID when the desktop app has registered it
//!   (Start-menu shortcut), otherwise under PowerShell's own always-registered
//!   id, because Windows silently drops toasts for an unknown id.

use std::process::{Command, Stdio};

pub const APP_NAME: &str = "PARABOLA";
pub const DESKTOP_ENTRY: &str = "org.deptoftheunseen.PARABOLA";

/// Shows one notification now. Returns true when the OS accepted it.
pub fn post(title: &str, body: &str, deep_link: Option<&str>) -> bool {
    let _ = deep_link;
    #[cfg(target_os = "linux")]
    {
        return post_linux(title, body);
    }
    #[cfg(target_os = "macos")]
    {
        return post_macos(title, body);
    }
    #[cfg(target_os = "windows")]
    {
        return post_windows(title, body, deep_link);
    }
    #[allow(unreachable_code)]
    {
        let _ = (title, body);
        false
    }
}

fn quiet(mut cmd: Command) -> bool {
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// GVariant text-format string literal.
pub fn gvariant_string(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('\'');
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '\'' => out.push_str("\\'"),
            '\n' => out.push_str("\\n"),
            _ => out.push(c),
        }
    }
    out.push('\'');
    out
}

#[cfg(target_os = "linux")]
fn post_linux(title: &str, body: &str) -> bool {
    let mut gdbus = Command::new("gdbus");
    gdbus.args([
        "call",
        "--session",
        "--dest",
        "org.freedesktop.Notifications",
        "--object-path",
        "/org/freedesktop/Notifications",
        "--method",
        "org.freedesktop.Notifications.Notify",
    ]);
    gdbus
        .arg(gvariant_string(APP_NAME))
        .arg("0")
        .arg(gvariant_string(DESKTOP_ENTRY))
        .arg(gvariant_string(title))
        .arg(gvariant_string(body))
        .arg("@as []")
        .arg(format!(
            "{{'desktop-entry': <{}>, 'urgency': <byte 1>}}",
            gvariant_string(DESKTOP_ENTRY)
        ))
        .arg("int32 -1");
    if quiet(gdbus) {
        return true;
    }
    let mut ns = Command::new("notify-send");
    ns.args(["-a", APP_NAME, "-i", DESKTOP_ENTRY, "--", title, body]);
    quiet(ns)
}

#[cfg(target_os = "macos")]
fn post_macos(title: &str, body: &str) -> bool {
    let mut cmd = Command::new("osascript");
    cmd.args([
        "-e",
        "on run argv",
        "-e",
        "display notification (item 2 of argv) with title (item 1 of argv)",
        "-e",
        "end run",
        title,
        body,
    ]);
    quiet(cmd)
}

pub fn xml_escape(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;")
}

#[cfg(target_os = "windows")]
fn post_windows(title: &str, body: &str, deep_link: Option<&str>) -> bool {
    const POWERSHELL_AUMID: &str =
        "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\\WindowsPowerShell\\v1.0\\powershell.exe";
    let registered = std::env::var_os("APPDATA")
        .map(|a| {
            std::path::Path::new(&a)
                .join("Microsoft\\Windows\\Start Menu\\Programs\\PARABOLA.lnk")
                .exists()
        })
        .unwrap_or(false);
    let aumid = if registered { DESKTOP_ENTRY } else { POWERSHELL_AUMID };
    let launch = match deep_link {
        Some(l) if !l.is_empty() => {
            format!(" activationType=\"protocol\" launch=\"{}\"", xml_escape(l))
        }
        _ => String::new(),
    };
    let xml = format!(
        "<toast{launch}><visual><binding template=\"ToastGeneric\"><text>{}</text><text>{}</text></binding></visual></toast>",
        xml_escape(title),
        xml_escape(body)
    );
    let ps = |s: &str| format!("'{}'", s.replace('\'', "''"));
    let script = format!(
        "$ErrorActionPreference='Stop'\n\
         [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > $null\n\
         [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] > $null\n\
         $x = New-Object Windows.Data.Xml.Dom.XmlDocument; $x.LoadXml({})\n\
         [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier({}).Show([Windows.UI.Notifications.ToastNotification]::new($x))\n",
        ps(&xml),
        ps(aumid)
    );
    let utf16: Vec<u8> = script.encode_utf16().flat_map(|u| u.to_le_bytes()).collect();
    let encoded = base64(&utf16);
    let mut cmd = Command::new("powershell.exe");
    cmd.args([
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-EncodedCommand",
        &encoded,
    ]);
    quiet(cmd)
}

/// Standard base64 (PowerShell `-EncodedCommand`); avoids a dependency.
pub fn base64(bytes: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b = [chunk[0], *chunk.get(1).unwrap_or(&0), *chunk.get(2).unwrap_or(&0)];
        let n = ((b[0] as u32) << 16) | ((b[1] as u32) << 8) | b[2] as u32;
        out.push(T[(n >> 18) as usize & 63] as char);
        out.push(T[(n >> 12) as usize & 63] as char);
        out.push(if chunk.len() > 1 { T[(n >> 6) as usize & 63] as char } else { '=' });
        out.push(if chunk.len() > 2 { T[n as usize & 63] as char } else { '=' });
    }
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn base64_matches_rfc4648_vectors() {
        assert_eq!(super::base64(b""), "");
        assert_eq!(super::base64(b"f"), "Zg==");
        assert_eq!(super::base64(b"fo"), "Zm8=");
        assert_eq!(super::base64(b"foobar"), "Zm9vYmFy");
    }

    use super::*;

    #[test]
    fn gvariant_literal_escapes_quotes_backslashes_newlines() {
        assert_eq!(gvariant_string("a'b\\c\nd"), r"'a\'b\\c\nd'");
    }

    #[test]
    fn xml_escape_covers_markup() {
        assert_eq!(xml_escape("<a & \"b\">"), "&lt;a &amp; &quot;b&quot;&gt;");
    }
}
