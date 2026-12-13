//! Terminal output that reads well in VoiceOver, Orca and NVDA.
//!
//! Screen readers speak every character a terminal shows, so ASCII art,
//! `=== rules ===`, `|` separators and colour codes are noise. When a screen
//! reader is on (or `PARABOLA_SCREEN_READER=1`), everything written to the
//! terminal passes through [`speakable`]. Piped output is never touched, so
//! scripts and JSON stay byte-exact.

use std::io::IsTerminal;

/// `PARABOLA_SCREEN_READER=1|0` decides; otherwise VoiceOver (macOS) or Orca
/// (Linux) being on.
pub fn active() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(detect)
}

fn detect() -> bool {
    match std::env::var("PARABOLA_SCREEN_READER").ok().as_deref().map(str::trim) {
        Some("1" | "true" | "yes" | "on") => return true,
        Some("0" | "false" | "no" | "off") => return false,
        _ => {}
    }
    let out = |cmd: &str, args: &[&str]| {
        std::process::Command::new(cmd)
            .args(args)
            .stderr(std::process::Stdio::null())
            .output()
            .map(|o| o.status.success() && String::from_utf8_lossy(&o.stdout).trim() == "1")
            .unwrap_or(false)
    };
    if cfg!(target_os = "macos") {
        return out("defaults", &["read", "com.apple.universalaccess", "voiceOverOnOffKey"]);
    }
    if cfg!(target_os = "linux") {
        return std::process::Command::new("pgrep")
            .args(["-x", "orca"])
            .stdout(std::process::Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
    }
    false
}

/// Rewrites one chunk of terminal text so it reads aloud cleanly.
pub fn speakable(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut chars = text.chars().peekable();
    // Drop ANSI escape sequences.
    while let Some(c) = chars.next() {
        if c == '\x1b' {
            if chars.peek() == Some(&'[') {
                chars.next();
                while let Some(&n) = chars.peek() {
                    chars.next();
                    if n.is_ascii_alphabetic() {
                        break;
                    }
                }
            }
            continue;
        }
        out.push(c);
    }
    let lines: Vec<String> = out
        .split('\n')
        .map(|line| {
            let mut l = line.to_string();
            for bar in ['│', '┃', '║', '┆'] {
                l = l.replace(bar, " ");
            }
            l = l.replace(" | ", ". ").replace(" |", ".").replace("| ", "");
            // Rules and banners: runs of 3+ decoration characters.
            let mut cleaned = String::with_capacity(l.len());
            let cs: Vec<char> = l.chars().collect();
            let mut i = 0;
            while i < cs.len() {
                let deco = |c: char| "=─━═-*#_~┄┈╌".contains(c) || ('\u{2500}'..='\u{257F}').contains(&c);
                if deco(cs[i]) {
                    let mut j = i;
                    while j < cs.len() && deco(cs[j]) {
                        j += 1;
                    }
                    if j - i >= 3 {
                        i = j;
                        continue;
                    }
                }
                if ('\u{2500}'..='\u{257F}').contains(&cs[i]) {
                    i += 1; // stray box-drawing corner
                    continue;
                }
                cleaned.push(cs[i]);
                i += 1;
            }
            let t = cleaned.trim_end();
            // "   === CAST STAGE ===" became "   CAST STAGE": say it as a heading.
            if t.trim().is_empty() && !line.trim().is_empty() {
                return String::new();
            }
            if line.contains("===") && !t.ends_with(['.', ':', '?', '!']) {
                return format!("{}.", t.trim());
            }
            t.to_string()
        })
        .collect();
    lines.join("\n")
}

/// Sends this process's stdout through [`speakable`] when a screen reader
/// is on and stdout is a terminal. Returns whether it did.
pub fn install_if_active() -> bool {
    if !std::io::stdout().is_terminal() || !active() {
        return false;
    }
    #[cfg(unix)]
    {
        unix::install()
    }
    #[cfg(not(unix))]
    {
        false
    }
}

#[cfg(unix)]
mod unix {
    use std::fs::File;
    use std::io::{Read, Write};
    use std::os::fd::FromRawFd;

    unsafe extern "C" {
        fn pipe(fds: *mut i32) -> i32;
        fn dup(fd: i32) -> i32;
        fn dup2(from: i32, to: i32) -> i32;
    }

    pub fn install() -> bool {
        let mut fds = [0i32; 2];
        // SAFETY: plain POSIX fd calls on fds this function owns.
        unsafe {
            if pipe(fds.as_mut_ptr()) != 0 {
                return false;
            }
            let tty = dup(1);
            if tty < 0 || dup2(fds[1], 1) < 0 {
                return false;
            }
            let mut reader = File::from_raw_fd(fds[0]);
            let mut tty = File::from_raw_fd(tty);
            std::thread::spawn(move || {
                let mut buf = [0u8; 8192];
                let mut pending = Vec::new();
                while let Ok(n) = reader.read(&mut buf) {
                    if n == 0 {
                        break;
                    }
                    pending.extend_from_slice(&buf[..n]);
                    // Keep a split UTF-8 sequence for the next read.
                    let cut = match std::str::from_utf8(&pending) {
                        Ok(_) => pending.len(),
                        Err(e) if e.error_len().is_none() => e.valid_up_to(),
                        Err(_) => pending.len(),
                    };
                    let text = String::from_utf8_lossy(&pending[..cut]).into_owned();
                    pending.drain(..cut);
                    let _ = tty.write_all(super::speakable(&text).as_bytes());
                    let _ = tty.flush();
                }
            });
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::speakable;

    #[test]
    fn decoration_goes_words_stay() {
        assert_eq!(speakable("\n=== CAST STAGE ===\nConnected: yes | Mode: wheel"), "\nCAST STAGE.\nConnected: yes. Mode: wheel");
        assert_eq!(speakable("\x1b[38;2;1;2;3mSun\x1b[0m 12°"), "Sun 12°");
        assert_eq!(speakable("────────────"), "");
        assert_eq!(speakable("│ Moon │ 4° Leo │"), "  Moon   4° Leo");
        assert_eq!(speakable("pick 1-3 > "), "pick 1-3 >");
    }
}
