//! Tiny text language ("motion script") compiled into [`MediaProductionSpec`].

use crate::media_production::{
    FrameRate, MediaOverlaySpec, MediaProductionSpec, MediaSceneKind, MediaThemePreset,
    OverlayAnimationKind, OverlayKind,
};

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MotionCompileOptions {
    pub jd_now: f64,
    #[serde(default)]
    pub output_path: Option<String>,
    #[serde(default)]
    pub lat: Option<f64>,
    #[serde(default)]
    pub lon: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompiledMotionScript {
    pub title: String,
    pub spec: MediaProductionSpec,
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone)]
struct Cue {
    line: usize,
    overlay: MediaOverlaySpec,
}

#[derive(Debug, Clone, Copy)]
struct Timelapse {
    line: usize,
    start: f64,
    end: f64,
    days: f64,
}

struct CompileState {
    title: String,
    jd_start_ut: f64,
    lat: Option<f64>,
    lon: Option<f64>,
    width: u32,
    height: u32,
    fps: FrameRate,
    theme: MediaThemePreset,
    transparent_background: bool,
    scene: MediaSceneKind,
    explicit_duration: Option<f64>,
    cues: Vec<Cue>,
    timelapses: Vec<Timelapse>,
}

impl CompileState {
    fn new(opts: &MotionCompileOptions) -> Self {
        Self {
            title: "Untitled".to_string(),
            jd_start_ut: opts.jd_now,
            lat: None,
            lon: None,
            width: 1080,
            height: 1920,
            fps: FrameRate::default(),
            theme: MediaThemePreset::Obsidian,
            transparent_background: false,
            scene: MediaSceneKind::StandardChart,
            explicit_duration: None,
            cues: Vec::new(),
            timelapses: Vec::new(),
        }
    }
}

// ── internals ───────────────────────────────────────────────────────────────

#[derive(Debug, Clone)]
struct Token {
    text: String,
    quoted: bool,
}

/// A `#` that is immediately followed by six hex digits is a color token
/// (`#RRGGBB`) rather than a comment marker.
fn looks_like_color(chars: &[char], i: usize) -> bool {
    if i >= chars.len() || chars[i] != '#' {
        return false;
    }
    let start = i + 1;
    let end = start + 6;
    if end > chars.len() {
        return false;
    }
    for &c in &chars[start..end] {
        if !c.is_ascii_hexdigit() {
            return false;
        }
    }
    end == chars.len() || chars[end].is_whitespace()
}

fn tokenize_line(line: &str, line_no: usize) -> Result<Vec<Token>, String> {
    let chars: Vec<char> = line.chars().collect();
    let n = chars.len();
    let mut tokens = Vec::new();
    let mut i = 0;
    while i < n {
        while i < n && chars[i].is_whitespace() {
            i += 1;
        }
        if i >= n {
            break;
        }
        if chars[i] == '#' {
            if looks_like_color(&chars, i) {
                let mut text = String::new();
                while i < n && !chars[i].is_whitespace() {
                    text.push(chars[i]);
                    i += 1;
                }
                tokens.push(Token { text, quoted: false });
            } else {
                break;
            }
        } else if chars[i] == '"' {
            i += 1;
            let mut text = String::new();
            let mut closed = false;
            while i < n {
                match chars[i] {
                    '\\' => {
                        i += 1;
                        if i >= n {
                            return Err(err(line_no, "unterminated string"));
                        }
                        match chars[i] {
                            '"' => text.push('"'),
                            '\\' => text.push('\\'),
                            other => {
                                text.push('\\');
                                text.push(other);
                            }
                        }
                        i += 1;
                    }
                    '"' => {
                        i += 1;
                        closed = true;
                        break;
                    }
                    other => {
                        text.push(other);
                        i += 1;
                    }
                }
            }
            if !closed {
                return Err(err(line_no, "unterminated string"));
            }
            tokens.push(Token { text, quoted: true });
        } else {
            let mut text = String::new();
            while i < n && !chars[i].is_whitespace() && chars[i] != '#' {
                text.push(chars[i]);
                i += 1;
            }
            tokens.push(Token { text, quoted: false });
        }
    }
    Ok(tokens)
}

fn err(line: usize, msg: impl Into<String>) -> String {
    format!("line {line}: {}", msg.into())
}

/// Parses `1.5`, `m:ss`, or `m:ss.f` into seconds.
fn parse_secs(raw: &str) -> Option<f64> {
    let raw = raw.trim();
    if let Some((mins, secs)) = raw.split_once(':') {
        let m: f64 = mins.trim().parse().ok()?;
        let s: f64 = secs.trim().parse().ok()?;
        if m < 0.0 || s < 0.0 || s >= 60.0 {
            return None;
        }
        Some(m * 60.0 + s)
    } else {
        raw.parse::<f64>().ok()
    }
}

/// Parses a cue time token: `S`, `S-E`, or `S+D`. A lone `S` gets a 3s tail.
fn parse_range(raw: &str, line: usize) -> Result<(f64, f64), String> {
    if let Some(idx) = raw.find('+') {
        if idx == 0 {
            return Err(err(line, format!("invalid cue time '{raw}'")));
        }
        let start = parse_secs(&raw[..idx])
            .ok_or_else(|| err(line, format!("invalid start time '{raw}'")))?;
        let dur = parse_secs(&raw[idx + 1..])
            .ok_or_else(|| err(line, format!("invalid duration '{raw}'")))?;
        Ok((start, start + dur))
    } else if let Some(idx) = raw.find('-') {
        if idx == 0 {
            return Err(err(line, format!("invalid cue time '{raw}'")));
        }
        let start = parse_secs(&raw[..idx])
            .ok_or_else(|| err(line, format!("invalid start time '{raw}'")))?;
        let end = parse_secs(&raw[idx + 1..])
            .ok_or_else(|| err(line, format!("invalid end time '{raw}'")))?;
        Ok((start, end))
    } else {
        let start = parse_secs(raw).ok_or_else(|| err(line, format!("invalid cue time '{raw}'")))?;
        Ok((start, start + 3.0))
    }
}

fn parse_date_ymd(raw: &str) -> Option<(i32, u32, u32)> {
    let parts: Vec<&str> = raw.split('-').collect();
    if parts.len() != 3 {
        return None;
    }
    let y: i32 = parts[0].parse().ok()?;
    let m: u32 = parts[1].parse().ok()?;
    let d: u32 = parts[2].parse().ok()?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    Some((y, m, d))
}

fn parse_hhmm(raw: &str) -> Option<(u32, u32)> {
    let (h, m) = raw.split_once(':')?;
    let h: u32 = h.parse().ok()?;
    let m: u32 = m.parse().ok()?;
    if h > 23 || m > 59 {
        return None;
    }
    Some((h, m))
}

/// Gregorian calendar date (UTC) to Julian Day via Meeus.
fn jd_from_gregorian(year: i32, month: u32, day: u32, hour: f64) -> f64 {
    let y = if month <= 2 {
        year as f64 - 1.0
    } else {
        year as f64
    };
    let m = if month <= 2 { month + 12 } else { month };
    let a = (y / 100.0).floor();
    let b = 2.0 - a + (a / 4.0).floor();
    (365.25 * (y + 4716.0)).floor()
        + (30.6001 * (m as f64 + 1.0)).floor()
        + day as f64
        + b
        - 1524.5
        + hour / 24.0
}

fn parse_at_value(tokens: &[Token], line: usize, default_jd: f64) -> Result<f64, String> {
    if tokens.is_empty() {
        return Err(err(line, "at requires a value"));
    }
    let first = tokens[0].text.trim();
    if first.eq_ignore_ascii_case("now") {
        if tokens.len() != 1 {
            return Err(err(line, "unexpected tokens after 'now'"));
        }
        return Ok(default_jd);
    }
    if tokens.len() == 2 {
        let (y, m, d) = parse_date_ymd(first)
            .ok_or_else(|| err(line, format!("invalid date '{first}'")))?;
        let (h, min) = parse_hhmm(&tokens[1].text)
            .ok_or_else(|| err(line, format!("invalid time '{}'", tokens[1].text)))?;
        return Ok(jd_from_gregorian(y, m, d, h as f64 + min as f64 / 60.0));
    }
    if tokens.len() == 1 {
        if let Ok(jd) = first.parse::<f64>() {
            if jd.is_finite() {
                return Ok(jd);
            }
        }
        let (y, m, d) = parse_date_ymd(first)
            .ok_or_else(|| err(line, format!("invalid at value '{first}'")))?;
        return Ok(jd_from_gregorian(y, m, d, 0.0));
    }
    Err(err(line, "invalid at value"))
}

fn parse_header(
    state: &mut CompileState,
    tokens: &[Token],
    line: usize,
    opts: &MotionCompileOptions,
) -> Result<(), String> {
    let kw = tokens[0].text.to_ascii_lowercase();
    match kw.as_str() {
        "title" => {
            if tokens.len() != 2 || !tokens[1].quoted {
                return Err(err(line, "title requires a quoted string"));
            }
            state.title = tokens[1].text.clone();
        }
        "at" => {
            state.jd_start_ut = parse_at_value(&tokens[1..], line, opts.jd_now)?;
        }
        "place" => {
            if tokens.len() != 2 {
                return Err(err(line, "place requires lat,lon"));
            }
            let (lat_s, lon_s) = tokens[1]
                .text
                .split_once(',')
                .ok_or_else(|| err(line, "place requires lat,lon"))?;
            let lat: f64 = lat_s.trim().parse().map_err(|_| err(line, "invalid latitude"))?;
            let lon: f64 = lon_s.trim().parse().map_err(|_| err(line, "invalid longitude"))?;
            if !(-90.0..=90.0).contains(&lat) {
                return Err(err(line, "latitude must be in -90..=90"));
            }
            if !(-180.0..=180.0).contains(&lon) {
                return Err(err(line, "longitude must be in -180..=180"));
            }
            state.lat = Some(lat);
            state.lon = Some(lon);
        }
        "size" => {
            if tokens.len() != 2 {
                return Err(err(line, "size requires a value"));
            }
            let val = tokens[1].text.to_ascii_lowercase();
            match val.as_str() {
                "portrait" => {
                    state.width = 1080;
                    state.height = 1920;
                }
                "landscape" => {
                    state.width = 1920;
                    state.height = 1080;
                }
                "square" => {
                    state.width = 1080;
                    state.height = 1080;
                }
                _ => {
                    let (w_s, h_s) = val
                        .split_once('x')
                        .ok_or_else(|| err(line, "size must be WxH or portrait|landscape|square"))?;
                    let w: u32 = w_s.trim().parse().map_err(|_| err(line, "invalid width"))?;
                    let h: u32 = h_s.trim().parse().map_err(|_| err(line, "invalid height"))?;
                    if !(64..=3840).contains(&w) || !(64..=3840).contains(&h) {
                        return Err(err(line, "size must be in 64..=3840"));
                    }
                    state.width = w;
                    state.height = h;
                }
            }
        }
        "fps" => {
            if tokens.len() != 2 {
                return Err(err(line, "fps requires a value"));
            }
            let n: u32 = tokens[1].text.parse().map_err(|_| err(line, "invalid fps"))?;
            if !(1..=120).contains(&n) {
                return Err(err(line, "fps must be in 1..=120"));
            }
            state.fps = FrameRate::new(n, 1).map_err(|e| err(line, e))?;
        }
        "theme" => {
            if tokens.len() != 2 {
                return Err(err(line, "theme requires a value"));
            }
            match tokens[1].text.to_ascii_lowercase().as_str() {
                "obsidian" => state.theme = MediaThemePreset::Obsidian,
                "gold" => state.theme = MediaThemePreset::HelioGold,
                "transparent" => {
                    state.theme = MediaThemePreset::TransparentStage;
                    state.transparent_background = true;
                }
                other => return Err(err(line, format!("unknown theme '{other}'"))),
            }
        }
        "scene" => {
            if tokens.len() != 2 {
                return Err(err(line, "scene requires a value"));
            }
            state.scene = match tokens[1].text.to_ascii_lowercase().as_str() {
                "chart" => MediaSceneKind::StandardChart,
                "animated" => MediaSceneKind::AnimatedChart,
                "combined" => MediaSceneKind::CombinedScene,
                "globe" => MediaSceneKind::AcgGlobe,
                other => return Err(err(line, format!("unknown scene '{other}'"))),
            };
        }
        "duration" => {
            if tokens.len() != 2 {
                return Err(err(line, "duration requires a value"));
            }
            let secs =
                parse_secs(&tokens[1].text).ok_or_else(|| err(line, "invalid duration"))?;
            if !(secs > 0.0) {
                return Err(err(line, "duration must be positive"));
            }
            state.explicit_duration = Some(secs);
        }
        other => return Err(err(line, format!("unknown directive '{other}'"))),
    }
    Ok(())
}

fn z_for(kind: OverlayKind) -> i32 {
    match kind {
        OverlayKind::Title => 5,
        OverlayKind::Tooltip => 4,
        OverlayKind::Caption => 3,
        OverlayKind::Card => 2,
    }
}

fn base_overlay(kind: OverlayKind) -> MediaOverlaySpec {
    MediaOverlaySpec {
        id: String::new(),
        text: String::new(),
        subtitle: String::new(),
        x_norm: 0.05,
        y_norm: 0.78,
        width_norm: 0.42,
        font_size: 18.0,
        font_weight: 700,
        text_color_argb: 0xFFEDF2FA,
        bg_color_argb: 0xE00F1623,
        border_color_argb: 0xAA7CE0F4,
        opacity: 1.0,
        z_index: z_for(kind),
        start_sec: 0.0,
        end_sec: 0.0,
        entry_duration_sec: 0.3,
        exit_duration_sec: 0.3,
        animation: OverlayAnimationKind::SlideUp,
        kind,
        anchor: None,
        anchor_b: None,
        fields: Vec::new(),
    }
}

fn parse_anim(raw: &str, line: usize) -> Result<OverlayAnimationKind, String> {
    match raw.to_ascii_lowercase().as_str() {
        "fade" => Ok(OverlayAnimationKind::Fade),
        "slide" => Ok(OverlayAnimationKind::SlideUp),
        "pop" => Ok(OverlayAnimationKind::ScalePop),
        other => Err(err(line, format!("unknown animation '{other}'"))),
    }
}

fn parse_color(raw: &str, line: usize) -> Result<i64, String> {
    let hex = raw.strip_prefix('#').unwrap_or(raw);
    if hex.len() != 6 || !hex.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(err(line, format!("invalid color '{raw}'")));
    }
    let rgb = i64::from_str_radix(hex, 16).map_err(|_| err(line, format!("invalid color '{raw}'")))?;
    Ok(0xFF00_0000 | rgb)
}

fn parse_trailing(
    ov: &mut MediaOverlaySpec,
    tokens: &[Token],
    mut i: usize,
    line: usize,
    color_sets_text: bool,
) -> Result<(), String> {
    while i < tokens.len() {
        let kw = tokens[i].text.to_ascii_lowercase();
        if kw == "anim" {
            i += 1;
            if i >= tokens.len() {
                return Err(err(line, "anim requires a value"));
            }
            ov.animation = parse_anim(&tokens[i].text, line)?;
        } else if kw == "color" {
            i += 1;
            if i >= tokens.len() {
                return Err(err(line, "color requires a value"));
            }
            let argb = parse_color(&tokens[i].text, line)?;
            ov.border_color_argb = argb;
            if color_sets_text {
                ov.text_color_argb = argb;
            }
        } else {
            return Err(err(line, format!("unexpected token '{}'", tokens[i].text)));
        }
        i += 1;
    }
    Ok(())
}

fn parse_text_subtitle_options(
    ov: &mut MediaOverlaySpec,
    tokens: &[Token],
    line: usize,
    color_sets_text: bool,
) -> Result<(), String> {
    let mut i = 0;
    if i >= tokens.len() || !tokens[i].quoted {
        return Err(err(line, "expected quoted text"));
    }
    ov.text = tokens[i].text.clone();
    i += 1;
    if i < tokens.len() && tokens[i].quoted {
        ov.subtitle = tokens[i].text.clone();
        i += 1;
    }
    parse_trailing(ov, tokens, i, line, color_sets_text)
}

fn parse_caption(tokens: &[Token], line: usize) -> Result<MediaOverlaySpec, String> {
    let mut ov = base_overlay(OverlayKind::Caption);
    ov.x_norm = 0.08;
    ov.y_norm = 0.80;
    ov.width_norm = 0.84;
    ov.font_size = 26.0;
    parse_text_subtitle_options(&mut ov, tokens, line, false)?;
    Ok(ov)
}

fn parse_title(tokens: &[Token], line: usize) -> Result<MediaOverlaySpec, String> {
    let mut ov = base_overlay(OverlayKind::Title);
    ov.x_norm = 0.08;
    ov.y_norm = 0.05;
    ov.width_norm = 0.84;
    ov.font_size = 34.0;
    ov.font_weight = 800;
    ov.animation = OverlayAnimationKind::ScalePop;
    parse_text_subtitle_options(&mut ov, tokens, line, true)?;
    Ok(ov)
}

fn parse_card(tokens: &[Token], line: usize) -> Result<MediaOverlaySpec, String> {
    let mut ov = base_overlay(OverlayKind::Card);
    let mut i = 0;
    if i >= tokens.len() || !tokens[i].quoted {
        return Err(err(line, "card requires quoted text"));
    }
    ov.text = tokens[i].text.clone();
    i += 1;
    if i < tokens.len() && tokens[i].quoted {
        ov.subtitle = tokens[i].text.clone();
        i += 1;
    }
    while i < tokens.len() {
        let kw = tokens[i].text.to_ascii_lowercase();
        match kw.as_str() {
            "at" => {
                i += 1;
                if i >= tokens.len() {
                    return Err(err(line, "at requires X,Y"));
                }
                let (x_s, y_s) = tokens[i]
                    .text
                    .split_once(',')
                    .ok_or_else(|| err(line, "at requires X,Y"))?;
                ov.x_norm = x_s.trim().parse().map_err(|_| err(line, "invalid X"))?;
                ov.y_norm = y_s.trim().parse().map_err(|_| err(line, "invalid Y"))?;
            }
            "w" => {
                i += 1;
                if i >= tokens.len() {
                    return Err(err(line, "w requires a width"));
                }
                ov.width_norm = tokens[i].text.parse().map_err(|_| err(line, "invalid width"))?;
            }
            "anim" | "color" => {
                parse_trailing(&mut ov, tokens, i, line, false)?;
                return Ok(ov);
            }
            other => return Err(err(line, format!("unexpected token '{other}'"))),
        }
        i += 1;
    }
    Ok(ov)
}

fn canonical_body(raw: &str) -> Option<String> {
    let canon = match raw.trim().to_ascii_lowercase().as_str() {
        "sun" | "☉" => "Sun",
        "moon" | "☽" => "Moon",
        "mercury" | "☿" => "Mercury",
        "venus" | "♀" => "Venus",
        "mars" | "♂" => "Mars",
        "jupiter" | "♃" => "Jupiter",
        "saturn" | "♄" => "Saturn",
        "uranus" | "♅" => "Uranus",
        "neptune" | "♆" => "Neptune",
        "pluto" | "♇" => "Pluto",
        "chiron" => "Chiron",
        _ => return None,
    };
    Some(canon.to_string())
}

fn parse_body_pair(raw: &str, line: usize) -> Result<(String, Option<String>), String> {
    let (first, second) = match raw.split_once('+') {
        Some((a, b)) => (a, Some(b)),
        None => (raw, None),
    };
    let anchor =
        canonical_body(first).ok_or_else(|| err(line, format!("unknown body '{first}'")))?;
    let anchor_b = match second {
        Some(b) => {
            Some(canonical_body(b).ok_or_else(|| err(line, format!("unknown body '{b}'")))?)
        }
        None => None,
    };
    Ok((anchor, anchor_b))
}

fn parse_fields(raw: &str, line: usize) -> Result<Vec<String>, String> {
    let mut out = Vec::new();
    for part in raw.split(',') {
        let field = part.trim().to_ascii_lowercase();
        if field.is_empty() {
            continue;
        }
        let canon = match field.as_str() {
            "name" => "name",
            "sign" => "sign",
            "degree" | "deg" => "degree",
            "house" => "house",
            "rx" | "retrograde" => "rx",
            "speed" => "speed",
            "aspect" => "aspect",
            "orb" => "orb",
            other => return Err(err(line, format!("unknown field '{other}'"))),
        };
        out.push(canon.to_string());
    }
    Ok(out)
}

fn parse_tip(tokens: &[Token], line: usize) -> Result<MediaOverlaySpec, String> {
    let mut ov = base_overlay(OverlayKind::Tooltip);
    ov.x_norm = 0.5;
    ov.y_norm = 0.5;
    ov.width_norm = 0.36;
    ov.font_size = 20.0;
    ov.animation = OverlayAnimationKind::ScalePop;

    if tokens.is_empty() {
        return Err(err(line, "tip requires a body"));
    }
    let (anchor, anchor_b) = parse_body_pair(&tokens[0].text, line)?;
    ov.anchor = Some(anchor);
    ov.anchor_b = anchor_b;

    let mut fields: Option<Vec<String>> = None;
    let mut i = 1;
    while i < tokens.len() {
        let tok = &tokens[i];
        if tok.quoted {
            if ov.text.is_empty() {
                ov.text = tok.text.clone();
            } else if ov.subtitle.is_empty() {
                ov.subtitle = tok.text.clone();
            } else {
                return Err(err(line, "too many quoted strings in tip"));
            }
            i += 1;
        } else {
            let kw = tok.text.to_ascii_lowercase();
            if kw == "anim" || kw == "color" {
                parse_trailing(&mut ov, tokens, i, line, true)?;
                break;
            }
            if fields.is_some() {
                return Err(err(line, "duplicate field list in tip"));
            }
            fields = Some(parse_fields(&tok.text, line)?);
            i += 1;
        }
    }

    if let Some(fs) = fields {
        ov.fields = fs;
    } else if ov.text.is_empty() {
        ov.fields = if ov.anchor_b.is_some() {
            vec!["aspect".to_string(), "orb".to_string()]
        } else {
            vec![
                "name".to_string(),
                "sign".to_string(),
                "degree".to_string(),
            ]
        };
    }
    Ok(ov)
}

fn parse_timelapse_days(raw: &str, line: usize) -> Result<f64, String> {
    let lower = raw.trim().to_ascii_lowercase();
    let split = lower
        .find(|c: char| c.is_ascii_alphabetic())
        .unwrap_or(lower.len());
    if split == 0 {
        return Err(err(line, format!("invalid timelapse amount '{raw}'")));
    }
    let amount: f64 = lower[..split]
        .parse()
        .map_err(|_| err(line, format!("invalid timelapse amount '{raw}'")))?;
    if !(amount > 0.0) {
        return Err(err(line, "timelapse amount must be positive"));
    }
    let mult = match &lower[split..] {
        "h" => 1.0 / 24.0,
        "d" => 1.0,
        "w" => 7.0,
        "mo" => 30.436875,
        "y" => 365.25,
        other => return Err(err(line, format!("unknown timelapse unit '{other}'"))),
    };
    Ok(amount * mult)
}

fn parse_cue(state: &mut CompileState, tokens: &[Token], line: usize) -> Result<(), String> {
    let raw_time = &tokens[0].text;
    let (start, end) = parse_range(raw_time, line)?;
    if !(end > start) || start < 0.0 {
        return Err(err(line, "cue end must be after start"));
    }
    let verb = tokens
        .get(1)
        .map(|t| t.text.to_ascii_lowercase())
        .ok_or_else(|| err(line, "cue line is missing a verb"))?;
    if verb == "timelapse" {
        if !raw_time.contains('-') && !raw_time.contains('+') {
            return Err(err(line, "timelapse requires an explicit range"));
        }
        if tokens.len() != 3 {
            return Err(err(line, "timelapse requires an amount like 3w"));
        }
        let days = parse_timelapse_days(&tokens[2].text, line)?;
        state.timelapses.push(Timelapse {
            line,
            start,
            end,
            days,
        });
        return Ok(());
    }
    let mut overlay = match verb.as_str() {
        "caption" => parse_caption(&tokens[2..], line)?,
        "title" => parse_title(&tokens[2..], line)?,
        "card" => parse_card(&tokens[2..], line)?,
        "tip" => parse_tip(&tokens[2..], line)?,
        other => return Err(err(line, format!("unknown cue verb '{other}'"))),
    };
    overlay.id = format!("cue{line}");
    overlay.start_sec = start;
    overlay.end_sec = end;
    state.cues.push(Cue { line, overlay });
    Ok(())
}

fn intervals_overlap(a_start: f64, a_end: f64, b_start: f64, b_end: f64) -> bool {
    a_start < b_end && b_start < a_end
}

fn build_time_warp(timelapses: &[Timelapse], duration: f64) -> Vec<[f64; 2]> {
    let total_days: f64 = timelapses.iter().map(|t| t.days).sum();
    if total_days <= 0.0 {
        return vec![[0.0, 0.0], [duration, 0.0]];
    }
    let mut warp = vec![[0.0, 0.0]];
    let mut cumulative = 0.0;
    for tl in timelapses {
        let p_before = cumulative / total_days;
        cumulative += tl.days;
        let p_after = cumulative / total_days;
        warp.push([tl.start, p_before]);
        warp.push([tl.end, p_after]);
    }
    warp.push([duration, cumulative / total_days]);

    let mut deduped: Vec<[f64; 2]> = Vec::with_capacity(warp.len());
    for point in warp {
        if let Some(last) = deduped.last() {
            if (last[0] - point[0]).abs() < 1e-12 && (last[1] - point[1]).abs() < 1e-12 {
                continue;
            }
        }
        deduped.push(point);
    }
    deduped
}

// ── end internals ────────────────────────────────────────────────────────────

pub fn compile_motion_script(
    source: &str,
    opts: &MotionCompileOptions,
) -> Result<CompiledMotionScript, String> {
    let mut state = CompileState::new(opts);
    for (idx, raw) in source.lines().enumerate() {
        let line = idx + 1;
        let tokens = tokenize_line(raw, line)?;
        let Some(first) = tokens.first() else {
            continue;
        };
        if !first.quoted && first.text.starts_with(|c: char| c.is_ascii_digit()) {
            parse_cue(&mut state, &tokens, line)?;
        } else {
            parse_header(&mut state, &tokens, line, opts)?;
        }
    }

    // Timelapses play in start order and must not overlap.
    state
        .timelapses
        .sort_by(|a, b| a.start.total_cmp(&b.start));
    for pair in state.timelapses.windows(2) {
        if intervals_overlap(pair[0].start, pair[0].end, pair[1].start, pair[1].end) {
            return Err(err(
                pair[1].line,
                format!("timelapse overlaps the one on line {}", pair[0].line),
            ));
        }
    }

    let latest_end = state
        .cues
        .iter()
        .map(|c| c.overlay.end_sec)
        .chain(state.timelapses.iter().map(|t| t.end))
        .fold(0.0_f64, f64::max);
    let duration = state.explicit_duration.unwrap_or(latest_end.max(1.0));

    let mut warnings = Vec::new();
    if let Some(d) = state.explicit_duration {
        for c in &state.cues {
            if c.overlay.end_sec > d + 1e-9 {
                warnings.push(err(c.line, format!("cue ends after the {d}s duration and will be cut")));
            }
        }
    }
    state
        .cues
        .sort_by(|a, b| a.overlay.start_sec.total_cmp(&b.overlay.start_sec));
    for (i, a) in state.cues.iter().enumerate() {
        for b in &state.cues[i + 1..] {
            let same_tip = a.overlay.kind == OverlayKind::Tooltip
                && b.overlay.kind == OverlayKind::Tooltip
                && a.overlay.anchor == b.overlay.anchor;
            if same_tip
                && intervals_overlap(
                    a.overlay.start_sec,
                    a.overlay.end_sec,
                    b.overlay.start_sec,
                    b.overlay.end_sec,
                )
            {
                warnings.push(err(
                    b.line,
                    format!(
                        "overlaps the {} tooltip on line {}",
                        b.overlay.anchor.as_deref().unwrap_or("?"),
                        a.line
                    ),
                ));
            }
        }
    }

    let total_days: f64 = state.timelapses.iter().map(|t| t.days).sum();
    let defaults = MediaProductionSpec::default();
    let spec = MediaProductionSpec {
        scene: state.scene,
        output_path: opts
            .output_path
            .clone()
            .unwrap_or_else(|| "/tmp/parabola_motion.mp4".to_string()),
        width: state.width,
        height: state.height,
        fps: state.fps,
        duration_sec: duration,
        jd_start_ut: state.jd_start_ut,
        jd_span_days: total_days.max(1e-4),
        lat: state.lat.or(opts.lat).unwrap_or(defaults.lat),
        lon: state.lon.or(opts.lon).unwrap_or(defaults.lon),
        theme: state.theme,
        transparent_background: state.transparent_background,
        overlays: state.cues.into_iter().map(|c| c.overlay).collect(),
        encode_video: true,
        script_driven: true,
        time_warp: build_time_warp(&state.timelapses, duration),
        ..defaults
    };
    Ok(CompiledMotionScript {
        title: state.title,
        spec,
        warnings,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const EXAMPLE: &str = r#"
title "Mercury Rx survival guide"
at 2024-04-01
size portrait
0-3     title "MERCURY RETROGRADE" "April 2024"
1-4     tip Mercury sign,degree,rx
4-9     timelapse 3w
5-8     tip Venus "Don't text your ex"
9-12    tip Sun+Moon
9+3     caption "Back up your files" anim fade color #00F0FF   # trailing comment
"#;

    fn opts() -> MotionCompileOptions {
        MotionCompileOptions { jd_now: 2460000.0, output_path: None, lat: Some(10.0), lon: Some(20.0) }
    }

    fn compile(src: &str) -> Result<CompiledMotionScript, String> {
        compile_motion_script(src, &opts())
    }

    #[test]
    fn compiles_the_example() {
        let c = compile(EXAMPLE).unwrap();
        assert_eq!(c.title, "Mercury Rx survival guide");
        let s = &c.spec;
        assert!(s.script_driven);
        assert_eq!((s.width, s.height), (1080, 1920));
        assert_eq!(s.duration_sec, 12.0);
        assert_eq!(s.time_warp, vec![[0.0, 0.0], [4.0, 0.0], [9.0, 1.0], [12.0, 1.0]]);
        assert!((s.jd_span_days - 21.0).abs() < 1e-9);
        assert!((s.jd_start_ut - 2460401.5).abs() < 1e-9, "{}", s.jd_start_ut);
        assert_eq!((s.lat, s.lon), (10.0, 20.0));

        let kinds: Vec<_> = s.overlays.iter().map(|o| o.kind).collect();
        use OverlayKind::*;
        assert_eq!(kinds, vec![Title, Tooltip, Tooltip, Tooltip, Caption]);
        let merc = &s.overlays[1];
        assert_eq!(merc.anchor.as_deref(), Some("Mercury"));
        assert_eq!(merc.fields, vec!["sign", "degree", "rx"]);
        assert_eq!((merc.start_sec, merc.end_sec), (1.0, 4.0));
        let venus = &s.overlays[2];
        assert_eq!(venus.text, "Don't text your ex");
        assert!(venus.fields.is_empty());
        let pair = &s.overlays[3];
        assert_eq!(pair.anchor_b.as_deref(), Some("Moon"));
        assert_eq!(pair.fields, vec!["aspect", "orb"]);
        let cap = &s.overlays[4];
        assert_eq!(cap.animation, OverlayAnimationKind::Fade);
        assert_eq!(cap.border_color_argb, 0xFF00F0FF);
        assert_eq!((cap.start_sec, cap.end_sec), (9.0, 12.0));
        assert!(c.warnings.is_empty(), "{:?}", c.warnings);

        let json = serde_json::to_string(s).unwrap();
        assert!(json.contains("\"scriptDriven\":true"));
        assert!(json.contains("\"kind\":\"tooltip\""));
    }

    #[test]
    fn times_dates_and_defaults() {
        assert_eq!(parse_secs("0:03.5"), Some(3.5));
        assert!((jd_from_gregorian(2000, 1, 1, 12.0) - 2451545.0).abs() < 1e-6);
        let c = compile("2 tip mars").unwrap();
        assert_eq!(c.spec.overlays[0].anchor.as_deref(), Some("Mars"));
        assert_eq!(c.spec.overlays[0].fields, vec!["name", "sign", "degree"]);
        assert_eq!(c.spec.overlays[0].end_sec, 5.0);
        assert_eq!(c.spec.jd_start_ut, 2460000.0);
        assert_eq!(c.spec.time_warp, vec![[0.0, 0.0], [5.0, 0.0]]);
    }

    #[test]
    fn errors_name_the_line() {
        let e = compile("title \"x\"\n\n1-2 tip Planet9").unwrap_err();
        assert!(e.starts_with("line 3:"), "{e}");
        let e = compile("0-5 timelapse 1d\n3-8 timelapse 2d").unwrap_err();
        assert!(e.starts_with("line "), "{e}");
        assert!(compile("1-2 tip Sun colour").unwrap_err().starts_with("line 1:"));
        assert!(compile("4-2 caption \"backwards\"").is_err());
    }

    #[test]
    fn warns_about_overlaps_and_cut_cues() {
        let c = compile("duration 3\n0-2 tip Sun\n1-4 tip Sun").unwrap();
        assert_eq!(c.warnings.len(), 2, "{:?}", c.warnings);
    }
}
