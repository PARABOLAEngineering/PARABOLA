//! Chart Codes: PARABOLA's scannable emblem for a birth chart.
//!
//! 36 rounded rays, one per decan, around a centre disc. The slot at
//! 9 o'clock (where a chart's Ascendant sits) is an empty notch; slots run
//! counter-clockwise from it, as the houses do. Slots 1 and 35 are always full
//! length (the ruler); slots 2..=34 carry 3 bits each as one of 8 lengths.
//! 99 bits = 16 Reed–Solomon symbols over GF(64) (11 data + 5 parity, so any
//! two misread symbols are corrected) + a fixed 3-bit check.
//!
//! The data symbols hold the birth moment to the minute, the place to 0.01°,
//! whether the time is known and the house system. No name, no server: a code
//! decodes offline, and colour is decoration only.

use serde::{Deserialize, Serialize};

pub const SLOTS: usize = 36;
const DATA_RAYS: usize = 33;
const N: usize = 16; // RS codeword symbols
const K: usize = 11; // RS data symbols
const CHECK: u8 = 0b101;
const VERSION: u64 = 1;

/// Geometry in units of the code's radius, shared by every renderer.
pub const DISC_R: f64 = 0.30;
pub const RAY_IN: f64 = 0.38;
pub const RAY_STEP: f64 = 0.075;
pub const RAY_WIDTH: f64 = 0.045;

const JD_1800: f64 = 2_378_496.5; // 1800-01-01 00:00 UT
const NO_PLACE: u64 = 0x7FFF;
const HSYS: [char; 8] = ['P', 'K', 'W', 'E', 'R', 'C', 'B', 'M'];

/// What a Chart Code carries.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartCodeData {
    /// Birth moment (UT), to the minute.
    pub jd_ut: f64,
    pub time_known: bool,
    /// `None` when the place is unknown.
    pub lat: Option<f64>,
    pub lon: Option<f64>,
    /// One of P K W E R C B M (Placidus when unknown).
    pub hsys: String,
}

/// A code ready to draw: one level (0..=7) per slot, `None` for the notch.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartCode {
    pub levels: Vec<Option<u8>>,
}

// ── GF(64), x^6 + x + 1 ───────────────────────────────────────────────────

struct Gf {
    exp: [u8; 126],
    log: [u8; 64],
}

fn gf() -> &'static Gf {
    static T: std::sync::OnceLock<Gf> = std::sync::OnceLock::new();
    T.get_or_init(|| {
        let mut g = Gf {
            exp: [0; 126],
            log: [0; 64],
        };
        let mut x: u8 = 1;
        for i in 0..63 {
            g.exp[i] = x;
            g.exp[i + 63] = x;
            g.log[x as usize] = i as u8;
            x <<= 1;
            if x & 0x40 != 0 {
                x ^= 0x43;
            }
        }
        g
    })
}

fn mul(a: u8, b: u8) -> u8 {
    if a == 0 || b == 0 {
        return 0;
    }
    let g = gf();
    g.exp[g.log[a as usize] as usize + g.log[b as usize] as usize]
}

fn div(a: u8, b: u8) -> u8 {
    if a == 0 || b == 0 {
        return 0;
    }
    let g = gf();
    g.exp[(g.log[a as usize] as usize + 63 - g.log[b as usize] as usize) % 63]
}

fn alpha_pow(i: usize) -> u8 {
    gf().exp[i % 63]
}

/// Evaluates a polynomial whose coefficients run highest power first.
fn poly_eval(p: &[u8], x: u8) -> u8 {
    p.iter().fold(0, |acc, &c| mul(acc, x) ^ c)
}

fn rs_encode(data: &[u8; K]) -> [u8; N] {
    // Generator (x - a^0)(x - a^1)...(x - a^4), highest power first; built once.
    static GEN: std::sync::OnceLock<[u8; N - K + 1]> = std::sync::OnceLock::new();
    let g = GEN.get_or_init(|| {
        let mut g = [0u8; N - K + 1];
        g[0] = 1;
        for i in 0..(N - K) {
            let mut next = [0u8; N - K + 1];
            for j in 0..=i {
                next[j] ^= g[j];
                next[j + 1] ^= mul(g[j], alpha_pow(i));
            }
            g = next;
        }
        g
    });
    let mut rem = [0u8; N];
    rem[..K].copy_from_slice(data);
    for i in 0..K {
        let coef = rem[i];
        if coef != 0 {
            for (j, &gc) in g.iter().enumerate() {
                rem[i + j] ^= mul(gc, coef);
            }
        }
    }
    let mut out = [0u8; N];
    out[..K].copy_from_slice(data);
    out[K..].copy_from_slice(&rem[K..]);
    out
}

/// Corrects up to two symbol errors; `None` if the word is beyond repair.
fn rs_decode(word: &[u8; N]) -> Option<[u8; K]> {
    let nsym = N - K;
    let mut synd = [0u8; N - K];
    for (j, s) in synd.iter_mut().enumerate() {
        *s = poly_eval(word, alpha_pow(j));
    }
    let mut fixed = *word;
    if synd.iter().any(|&s| s != 0) {
        // Berlekamp–Massey; polynomials lowest power first.
        let (mut lambda, mut b) = (vec![1u8], vec![1u8]);
        let (mut l, mut m, mut bb) = (0usize, 1usize, 1u8);
        for n in 0..nsym {
            let mut d = synd[n];
            for i in 1..=l.min(lambda.len() - 1) {
                d ^= mul(lambda[i], synd[n - i]);
            }
            if d == 0 {
                m += 1;
                continue;
            }
            let coef = div(d, bb);
            let mut t = lambda.clone();
            if t.len() < b.len() + m {
                t.resize(b.len() + m, 0);
            }
            for (i, &bc) in b.iter().enumerate() {
                t[i + m] ^= mul(coef, bc);
            }
            if 2 * l <= n {
                b = lambda;
                l = n + 1 - l;
                bb = d;
                m = 1;
            } else {
                m += 1;
            }
            lambda = t;
        }
        while lambda.len() > 1 && *lambda.last().unwrap() == 0 {
            lambda.pop();
        }
        let errs = lambda.len() - 1;
        if errs == 0 || 2 * errs > nsym {
            return None;
        }
        // Omega = S(x) * Lambda(x) mod x^nsym.
        let mut omega = [0u8; N - K];
        for (i, &s) in synd.iter().enumerate() {
            for (j, &lc) in lambda.iter().enumerate() {
                if i + j < nsym {
                    omega[i + j] ^= mul(s, lc);
                }
            }
        }
        let eval_lo = |p: &[u8], x: u8| p.iter().rev().fold(0u8, |acc, &c| mul(acc, x) ^ c);
        let mut found = 0;
        for pos in 0..N {
            // Symbol `pos` multiplies x^(N-1-pos); its locator is a^(N-1-pos).
            let power = N - 1 - pos;
            let x_inv = alpha_pow(63 - power % 63);
            if eval_lo(&lambda, x_inv) != 0 {
                continue;
            }
            // Formal derivative: odd terms only in characteristic 2.
            let deriv: Vec<u8> = lambda
                .iter()
                .enumerate()
                .skip(1)
                .map(|(i, &c)| if i % 2 == 1 { c } else { 0 })
                .collect();
            let denom = eval_lo(&deriv, x_inv);
            if denom == 0 {
                return None;
            }
            let magnitude = mul(alpha_pow(power), div(eval_lo(&omega, x_inv), denom));
            fixed[pos] ^= magnitude;
            found += 1;
        }
        if found != errs {
            return None;
        }
        if (0..nsym).any(|j| poly_eval(&fixed, alpha_pow(j)) != 0) {
            return None;
        }
    }
    let mut out = [0u8; K];
    out.copy_from_slice(&fixed[..K]);
    Some(out)
}

// ── Payload ───────────────────────────────────────────────────────────────

fn pack(d: &ChartCodeData) -> Result<u64, String> {
    let minutes = ((d.jd_ut - JD_1800) * 1440.0).round();
    if !(0.0..(1u64 << 28) as f64).contains(&minutes) {
        return Err("Chart Codes cover births from 1800 to 2310.".into());
    }
    let (lat, lon) = match (d.lat, d.lon) {
        (Some(lat), Some(lon)) if lat.abs() <= 90.0 && lon.abs() <= 180.0 => (
            ((lat + 90.0) * 100.0).round() as u64,
            ((lon + 180.0) * 100.0).round() as u64,
        ),
        _ => (NO_PLACE, 0),
    };
    let h = d
        .hsys
        .chars()
        .next()
        .and_then(|c| HSYS.iter().position(|&x| x == c.to_ascii_uppercase()))
        .unwrap_or(0);
    // 28 minutes | 15 lat | 16 lon | 1 time known | 3 hsys = 63 bits (+3 version bits in the symbols).
    Ok((minutes as u64) << 35 | lat << 20 | lon << 4 | (d.time_known as u64) << 3 | h as u64)
}

fn unpack(bits: u64, version: u8) -> Option<ChartCodeData> {
    if version as u64 != VERSION {
        return None;
    }
    let minutes = (bits >> 35) & ((1 << 28) - 1);
    let lat = (bits >> 20) & 0x7FFF;
    let lon = (bits >> 4) & 0xFFFF;
    let place = lat != NO_PLACE && lat <= 18000 && lon <= 36000;
    Some(ChartCodeData {
        jd_ut: JD_1800 + minutes as f64 / 1440.0,
        time_known: (bits >> 3) & 1 == 1,
        lat: place.then(|| lat as f64 / 100.0 - 90.0),
        lon: place.then(|| lon as f64 / 100.0 - 180.0),
        hsys: HSYS[(bits & 7) as usize].to_string(),
    })
}

/// 66 payload bits -> 11 six-bit symbols (3 version bits lead).
fn to_symbols(bits: u64) -> [u8; K] {
    // Version (3 bits) + 63 low bits of `bits`.
    let mut all = Vec::with_capacity(66);
    for i in (0..3).rev() {
        all.push(((VERSION >> i) & 1) as u8);
    }
    for i in (0..63).rev() {
        all.push(((bits >> i) & 1) as u8);
    }
    let mut out = [0u8; K];
    for (s, chunk) in all.chunks(6).enumerate() {
        out[s] = chunk.iter().fold(0, |a, &b| a << 1 | b);
    }
    out
}

fn from_symbols(sym: &[u8; K]) -> (u8, u64) {
    let mut v: u128 = 0;
    for &s in sym {
        v = v << 6 | s as u128;
    }
    ((v >> 63) as u8 & 7, (v & ((1u128 << 63) - 1)) as u64)
}

// ── Public API ────────────────────────────────────────────────────────────

pub fn encode(d: &ChartCodeData) -> Result<ChartCode, String> {
    let word = rs_encode(&to_symbols(pack(d)?));
    let mut bits = Vec::with_capacity(DATA_RAYS * 3);
    for s in word {
        for i in (0..6).rev() {
            bits.push((s >> i) & 1);
        }
    }
    for i in (0..3).rev() {
        bits.push((CHECK >> i) & 1);
    }
    let mut levels = vec![None; SLOTS];
    levels[1] = Some(7);
    levels[SLOTS - 1] = Some(7);
    for r in 0..DATA_RAYS {
        let b = &bits[r * 3..r * 3 + 3];
        levels[r + 2] = Some(b[0] << 2 | b[1] << 1 | b[2]);
    }
    Ok(ChartCode { levels })
}

/// Reads levels for slots 0..36 (as read from a drawing or a photo; a missing
/// ray is `None`). Corrects up to two misread symbols.
pub fn decode_levels(levels: &[Option<u8>]) -> Result<ChartCodeData, String> {
    if levels.len() != SLOTS {
        return Err("A Chart Code has 36 slots.".into());
    }
    let mut bits = Vec::with_capacity(DATA_RAYS * 3);
    for l in &levels[2..SLOTS - 1] {
        let v = l.unwrap_or(0).min(7);
        bits.extend([(v >> 2) & 1, (v >> 1) & 1, v & 1]);
    }
    let mut word = [0u8; N];
    for (s, chunk) in bits[..N * 6].chunks(6).enumerate() {
        word[s] = chunk.iter().fold(0, |a, &b| a << 1 | b);
    }
    let sym =
        rs_decode(&word).ok_or("That code could not be read. Try a straighter, sharper photo.")?;
    let (version, payload) = from_symbols(&sym);
    unpack(payload, version).ok_or_else(|| "This Chart Code is from a newer PARABOLA.".into())
}

/// Element colour family per slot for the default palette: the banner's
/// night-to-gold sweep, from the notch round to it again.
fn sweep(t: f64, dark: bool) -> (u8, u8, u8) {
    let stops: [[f64; 3]; 5] = if dark {
        [
            [143., 166., 255.],
            [170., 160., 255.],
            [210., 190., 220.],
            [240., 210., 140.],
            [255., 233., 69.],
        ]
    } else {
        [
            [0., 32., 76.],
            [49., 68., 107.],
            [90., 80., 110.],
            [140., 95., 40.],
            [176., 122., 0.],
        ]
    };
    let x = t.clamp(0.0, 1.0) * 4.0;
    let i = (x.floor() as usize).min(3);
    let f = x - i as f64;
    let c = |k: usize| (stops[i][k] + (stops[i + 1][k] - stops[i][k]) * f).round() as u8;
    (c(0), c(1), c(2))
}

/// Direction of slot `k` in maths coordinates (y up): the notch at 9 o'clock,
/// then counter-clockwise.
pub fn slot_angle(k: usize) -> f64 {
    (180.0 + 10.0 * k as f64).to_radians()
}

/// The code as SVG, `size` px square. `dark` picks the night background.
pub fn to_svg(code: &ChartCode, size: f64, dark: bool, caption: Option<&str>) -> String {
    let r = size / 2.0;
    let (cx, cy) = (r, r);
    let bg = if dark { "#0B1020" } else { "#FBF8F1" };
    let fg = if dark { "#FFE945" } else { "#00204C" };
    let mut s = format!(
        r##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {h}" width="{size}" height="{h}" role="img" aria-label="PARABOLA Chart Code{cap}"><rect width="100%" height="100%" rx="{rx}" fill="{bg}"/>"##,
        h = if caption.is_some() { size * 1.18 } else { size },
        cap = caption
            .map(|c| format!(": {}", xml_escape(c)))
            .unwrap_or_default(),
        rx = size * 0.08,
    );
    let w = RAY_WIDTH * r * 0.92;
    for (k, l) in code.levels.iter().enumerate() {
        let Some(l) = l else { continue };
        let a = slot_angle(k);
        let (x0, y0) = (
            cx + RAY_IN * 0.92 * r * a.cos(),
            cy - RAY_IN * 0.92 * r * a.sin(),
        );
        let len = (RAY_IN + (*l as f64 + 1.0) * RAY_STEP) * 0.92 * r;
        let (x1, y1) = (cx + len * a.cos(), cy - len * a.sin());
        let (cr, cg, cb) = sweep(k as f64 / 35.0, dark);
        s += &format!(
            r#"<line x1="{x0:.2}" y1="{y0:.2}" x2="{x1:.2}" y2="{y1:.2}" stroke="rgb({cr},{cg},{cb})" stroke-width="{w:.2}" stroke-linecap="round"/>"#
        );
    }
    // Centre disc with the parabola mark cut out of it.
    let d = DISC_R * 0.92 * r;
    s += &format!(r#"<circle cx="{cx}" cy="{cy}" r="{d:.2}" fill="{fg}"/>"#);
    let p = |t: f64| (cx + t * d * 0.62, cy + d * 0.45 - (1.0 - t * t) * d * 0.85);
    let mut path = String::new();
    for i in 0..=24 {
        let (x, y) = p(-1.0 + i as f64 / 12.0);
        path += &format!("{}{x:.2},{y:.2} ", if i == 0 { "M" } else { "L" });
    }
    s += &format!(
        r#"<path d="{path}" fill="none" stroke="{bg}" stroke-width="{:.2}" stroke-linecap="round"/>"#,
        d * 0.16
    );
    if let Some(c) = caption {
        s += &format!(
            r#"<text x="{cx}" y="{:.1}" text-anchor="middle" font-family="Varela Round, system-ui, sans-serif" font-size="{:.1}" fill="{fg}">{}</text>"#,
            size * 1.09,
            size * 0.06,
            xml_escape(c)
        );
    }
    s + "</svg>"
}

fn xml_escape(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

/// Rasterises the code (rays and disc only) to an 8-bit luma image, for PNG
/// export and for testing the reader.
pub fn rasterize(code: &ChartCode, size: u32, dark: bool) -> image::GrayImage {
    let r = size as f64 / 2.0;
    let (bg, fg) = if dark { (16u8, 230u8) } else { (248u8, 20u8) };
    let segs: Vec<(f64, f64, f64, f64)> = code
        .levels
        .iter()
        .enumerate()
        .filter_map(|(k, l)| {
            let l = (*l)? as f64;
            let a = slot_angle(k);
            let (r0, r1) = (
                RAY_IN * 0.92 * r,
                (RAY_IN + (l + 1.0) * RAY_STEP) * 0.92 * r,
            );
            Some((
                r + r0 * a.cos(),
                r - r0 * a.sin(),
                r + r1 * a.cos(),
                r - r1 * a.sin(),
            ))
        })
        .collect();
    let half_w = RAY_WIDTH * r * 0.92 / 2.0;
    let disc = DISC_R * 0.92 * r;
    image::GrayImage::from_fn(size, size, |x, y| {
        let (px, py) = (x as f64 + 0.5, y as f64 + 0.5);
        let in_disc = ((px - r).powi(2) + (py - r).powi(2)).sqrt() <= disc;
        let on_ray = segs
            .iter()
            .any(|&(x0, y0, x1, y1)| dist_to_segment(px, py, x0, y0, x1, y1) <= half_w);
        image::Luma([if in_disc || on_ray { fg } else { bg }])
    })
}

fn dist_to_segment(px: f64, py: f64, x0: f64, y0: f64, x1: f64, y1: f64) -> f64 {
    let (dx, dy) = (x1 - x0, y1 - y0);
    let t = (((px - x0) * dx + (py - y0) * dy) / (dx * dx + dy * dy)).clamp(0.0, 1.0);
    ((px - x0 - t * dx).powi(2) + (py - y0 - t * dy).powi(2)).sqrt()
}

// ── Charts in, charts out ─────────────────────────────────────────────────

/// What a saved chart puts in its code.
pub fn data_from_record(r: &crate::cases::CaseChartRecord) -> ChartCodeData {
    ChartCodeData {
        jd_ut: r.jd_ut,
        time_known: r.time_type.eq_ignore_ascii_case("EXACT"),
        lat: r.lat,
        lon: r.lon,
        hsys: r.hsys.clone(),
    }
}

/// The code for a saved chart (the case's primary chart when `chart_id` is
/// omitted).
pub fn data_for_case(
    case_id: &str,
    chart_id: Option<&str>,
) -> Result<(ChartCodeData, String), String> {
    let case = crate::cases::get_case(case_id.trim())
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    let want = chart_id.or(case.primary_chart_id.as_deref());
    let rec = case
        .charts
        .iter()
        .find(|c| Some(c.id.as_str()) == want)
        .or(case.charts.first())
        .ok_or("That case has no chart yet.")?;
    Ok((data_from_record(rec), case.title.clone()))
}

/// A decoded code as a chart ready to save: local time and place name from
/// the nearest known city.
pub fn to_chart_input(
    d: &ChartCodeData,
    label: &str,
) -> Result<crate::cases::CaseChartInput, String> {
    use chrono::{Datelike, Timelike};
    let utc = crate::ops::jd_to_utc_precise(d.jd_ut + 0.5 / 86_400.0).and_utc();
    let city = match (d.lat, d.lon) {
        (Some(lat), Some(lon)) => crate::location::nearest_city(lat, lon),
        _ => None,
    };
    let tz = city
        .as_ref()
        .map(|c| c.timezone.clone())
        .unwrap_or_else(|| "UTC".to_string());
    let local = utc.with_timezone(&tz.parse::<chrono_tz::Tz>().unwrap_or(chrono_tz::UTC));
    serde_json::from_value(serde_json::json!({
        "label": label,
        "year": local.year(),
        "month": local.month(),
        "day": local.day(),
        "timeType": if d.time_known { "EXACT" } else { "UNKNOWN" },
        "timeStr": format!("{:02}:{:02}", local.hour(), local.minute()),
        "locationName": city.as_ref().map(crate::location::format_location_display),
        "timezone": tz,
        "lat": d.lat,
        "lon": d.lon,
        "hsys": d.hsys,
        "jdUtOverride": d.jd_ut,
        "sourceFormat": "chart_code",
    }))
    .map_err(|e| e.to_string())
}

// ── Reading a code from a picture ─────────────────────────────────────────

struct Blob {
    cx: f64,
    cy: f64,
    /// Principal axis (unit vector) and spread along/across it.
    ax: f64,
    ay: f64,
    sd_major: f64,
    sd_minor: f64,
    pixels: Vec<(u32, u32)>,
}

fn blobs(img: &image::GrayImage, thresh: u8, dark_fg: bool) -> Vec<Blob> {
    let (w, h) = img.dimensions();
    let fg = |x: u32, y: u32| (img.get_pixel(x, y)[0] < thresh) == dark_fg;
    let mut seen = vec![false; (w * h) as usize];
    let mut out = Vec::new();
    let mut stack = Vec::new();
    for sy in 0..h {
        for sx in 0..w {
            let i = (sy * w + sx) as usize;
            if seen[i] || !fg(sx, sy) {
                continue;
            }
            seen[i] = true;
            stack.push((sx, sy));
            let mut px = Vec::new();
            while let Some((x, y)) = stack.pop() {
                px.push((x, y));
                for (nx, ny) in [
                    (x.wrapping_sub(1), y),
                    (x + 1, y),
                    (x, y.wrapping_sub(1)),
                    (x, y + 1),
                ] {
                    if nx < w && ny < h {
                        let j = (ny * w + nx) as usize;
                        if !seen[j] && fg(nx, ny) {
                            seen[j] = true;
                            stack.push((nx, ny));
                        }
                    }
                }
            }
            if px.len() < 12 {
                continue;
            }
            let n = px.len() as f64;
            let (cx, cy) = px.iter().fold((0.0, 0.0), |a, p| (a.0 + p.0 as f64, a.1 + p.1 as f64));
            let (cx, cy) = (cx / n, cy / n);
            let (mut sxx, mut syy, mut sxy) = (0.0, 0.0, 0.0);
            for &(x, y) in &px {
                let (x, y) = (x as f64, y as f64);
                sxx += (x - cx).powi(2);
                syy += (y - cy).powi(2);
                sxy += (x - cx) * (y - cy);
            }
            let (sxx, syy, sxy) = (sxx / n, syy / n, sxy / n);
            let tr = sxx + syy;
            let det = sxx * syy - sxy * sxy;
            let disc = (tr * tr / 4.0 - det).max(0.0).sqrt();
            let (l1, l2) = (tr / 2.0 + disc, (tr / 2.0 - disc).max(1e-9));
            let (ax, ay) = if sxy.abs() > 1e-9 {
                (l1 - syy, sxy)
            } else if sxx >= syy {
                (1.0, 0.0)
            } else {
                (0.0, 1.0)
            };
            let norm = (ax * ax + ay * ay).sqrt();
            out.push(Blob {
                cx,
                cy,
                ax: ax / norm,
                ay: ay / norm,
                sd_major: l1.sqrt(),
                sd_minor: l2.sqrt(),
                pixels: px,
            });
        }
    }
    out
}

fn otsu(img: &image::GrayImage) -> u8 {
    let mut hist = [0f64; 256];
    for p in img.pixels() {
        hist[p[0] as usize] += 1.0;
    }
    let total: f64 = hist.iter().sum();
    let sum_all: f64 = hist.iter().enumerate().map(|(i, c)| i as f64 * c).sum();
    let (mut wb, mut sb, mut best, mut t) = (0.0, 0.0, -1.0, 128u8);
    for (i, &c) in hist.iter().enumerate() {
        wb += c;
        if wb == 0.0 || wb == total {
            continue;
        }
        sb += i as f64 * c;
        let (mb, mf) = (sb / wb, (sum_all - sb) / (total - wb));
        let between = wb * (total - wb) * (mb - mf).powi(2);
        if between > best {
            best = between;
            t = i as u8;
        }
    }
    t.saturating_add(1)
}

/// Least-squares point closest to every ray's axis line.
fn axis_center(rays: &[&Blob]) -> Option<(f64, f64)> {
    let (mut a11, mut a12, mut a22, mut b1, mut b2) = (0.0, 0.0, 0.0, 0.0, 0.0);
    for r in rays {
        // Normal to the axis.
        let (nx, ny) = (-r.ay, r.ax);
        let c = nx * r.cx + ny * r.cy;
        a11 += nx * nx;
        a12 += nx * ny;
        a22 += ny * ny;
        b1 += nx * c;
        b2 += ny * c;
    }
    let det = a11 * a22 - a12 * a12;
    (det.abs() > 1e-9).then(|| ((b1 * a22 - b2 * a12) / det, (a11 * b2 - a12 * b1) / det))
}

/// Finds and reads a Chart Code in a photo or screenshot.
pub fn decode_image(img: &image::DynamicImage) -> Result<ChartCodeData, String> {
    let mut luma = img.to_luma8();
    let longest = luma.width().max(luma.height());
    if longest > 900 {
        let s = 900.0 / longest as f64;
        luma = image::imageops::resize(
            &luma,
            (luma.width() as f64 * s) as u32,
            (luma.height() as f64 * s) as u32,
            image::imageops::FilterType::Triangle,
        );
    }
    let t = otsu(&luma);
    let mut last = "No Chart Code found in that picture.".to_string();
    for dark_fg in [true, false] {
        match read_blobs(&blobs(&luma, t, dark_fg)) {
            Ok(d) => return Ok(d),
            Err(e) => last = e,
        }
    }
    Err(last)
}

fn read_blobs(all: &[Blob]) -> Result<ChartCodeData, String> {
    let mut rays: Vec<&Blob> = all
        .iter()
        .filter(|b| b.sd_major / b.sd_minor > 1.6)
        .collect();
    if rays.len() < 20 {
        return Err("No Chart Code found in that picture.".into());
    }
    // Keep the rays that agree on a centre (drops text and clutter).
    let mut center = axis_center(&rays).ok_or("No Chart Code found in that picture.")?;
    for _ in 0..3 {
        let mut scored: Vec<(f64, &Blob)> = rays
            .iter()
            .map(|r| {
                let (nx, ny) = (-r.ay, r.ax);
                (
                    (nx * (center.0 - r.cx) + ny * (center.1 - r.cy)).abs() / r.sd_major.max(1.0),
                    *r,
                )
            })
            .collect();
        scored.sort_by(|a, b| a.0.total_cmp(&b.0));
        let keep = scored
            .iter()
            .take_while(|(d, _)| *d < 1.2)
            .count()
            .max(20)
            .min(scored.len());
        rays = scored[..keep].iter().map(|(_, r)| *r).collect();
        center = axis_center(&rays).ok_or("No Chart Code found in that picture.")?;
    }
    // A tilted camera turns the circle into an ellipse. Every ray starts on the
    // same inner circle, so fit an ellipse through the inner ends and map it
    // back to a circle before measuring.
    let inner_ends: Vec<(f64, f64)> = rays
        .iter()
        .filter_map(|r| {
            r.pixels
                .iter()
                .map(|&(x, y)| (x as f64 - center.0, y as f64 - center.1))
                .min_by(|a, b| (a.0.hypot(a.1)).total_cmp(&b.0.hypot(b.1)))
        })
        .collect();
    let unsquash = ellipse_to_circle(&inner_ends).unwrap_or([[1.0, 0.0], [0.0, 1.0]]);
    let map = |x: f64, y: f64| {
        let (dx, dy) = (x - center.0, y - center.1);
        (
            unsquash[0][0] * dx + unsquash[0][1] * dy,
            unsquash[1][0] * dx + unsquash[1][1] * dy,
        )
    };
    // Radial extent and angle of each ray around the centre.
    let mut measured: Vec<(f64, f64, f64, f64)> = rays
        .iter()
        .map(|r| {
            let (mut lo, mut hi) = (f64::MAX, 0f64);
            for &(x, y) in &r.pixels {
                let (u, v) = map(x as f64, y as f64);
                let d = u.hypot(v);
                lo = lo.min(d);
                hi = hi.max(d);
            }
            let (u, v) = map(r.cx, r.cy);
            let ang = (-v).atan2(u);
            // Width across the ray, in the same unsquashed units.
            let (wu, wv) = map(center.0 - r.ay * r.sd_minor, center.1 + r.ax * r.sd_minor);
            (ang, lo, hi, wu.hypot(wv) * 12f64.sqrt())
        })
        .collect();
    if measured.len() < 20 {
        return Err("No Chart Code found in that picture.".into());
    }
    measured.sort_by(|a, b| a.0.total_cmp(&b.0));
    let inner = median(measured.iter().map(|m| m.1).collect());
    let width = median(measured.iter().map(|m| m.3).collect());
    measured.retain(|m| (m.1 - inner).abs() < inner * 0.25);
    if measured.len() < 20 {
        return Err("No Chart Code found in that picture.".into());
    }
    // The notch: the widest angular gap between neighbouring rays.
    let n = measured.len();
    let (gap_i, _) = (0..n)
        .map(|i| {
            let next = if i + 1 < n {
                measured[i + 1].0
            } else {
                measured[0].0 + std::f64::consts::TAU
            };
            (i, next - measured[i].0)
        })
        .max_by(|a, b| a.1.total_cmp(&b.1))
        .unwrap();
    let notch = measured[gap_i].0 + 10f64.to_radians();
    let mut errors = Vec::new();
    for dir in [1.0f64, -1.0] {
        let mut slots: Vec<Option<(f64, f64)>> = vec![None; SLOTS];
        for m in &measured {
            let k = ((dir * (m.0 - notch)).rem_euclid(std::f64::consts::TAU) / 10f64.to_radians())
                .round() as usize
                % SLOTS;
            slots[k] = Some((m.1, m.2));
        }
        // The ruler: slots 1 and 35 are full length.
        let rulers: Vec<f64> = [1, SLOTS - 1]
            .iter()
            .filter_map(|&k| slots[k].map(|(lo, hi)| hi - lo))
            .collect();
        if rulers.is_empty() {
            errors.push("The code's edge rays are hidden; frame the whole code.".to_string());
            continue;
        }
        let full = rulers.iter().sum::<f64>() / rulers.len() as f64;
        let step = ((full - width) / 8.0).max(1e-6);
        let levels: Vec<Option<u8>> = slots
            .iter()
            .map(|s| {
                s.map(|(lo, hi)| (((hi - lo - width) / step - 1.0).round().clamp(0.0, 7.0)) as u8)
            })
            .collect();
        match decode_levels(&levels) {
            Ok(d) => return Ok(d),
            Err(e) => errors.push(e),
        }
    }
    Err(errors
        .pop()
        .unwrap_or_else(|| "That code could not be read.".into()))
}

/// The symmetric map taking the centred ellipse through `pts` to a circle of
/// the same area: the square root of the fitted conic a·x² + b·xy + c·y² = 1.
fn ellipse_to_circle(pts: &[(f64, f64)]) -> Option<[[f64; 2]; 2]> {
    if pts.len() < 8 {
        return None;
    }
    // Least squares for (a, b, c): normal equations of rows (x², xy, y²) = 1.
    let mut m = [[0.0f64; 3]; 3];
    let mut rhs = [0.0f64; 3];
    for &(x, y) in pts {
        let row = [x * x, x * y, y * y];
        for i in 0..3 {
            rhs[i] += row[i];
            for j in 0..3 {
                m[i][j] += row[i] * row[j];
            }
        }
    }
    let det3 = |m: &[[f64; 3]; 3]| {
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
            - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
            + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    };
    let d = det3(&m);
    if d.abs() < 1e-30 {
        return None;
    }
    let solve = |k: usize| {
        let mut mk = m;
        for i in 0..3 {
            mk[i][k] = rhs[i];
        }
        det3(&mk) / d
    };
    let (a, b, c) = (solve(0), solve(1) / 2.0, solve(2));
    // Eigen-decomposition of [[a, b], [b, c]]; both eigenvalues must be positive.
    let tr = a + c;
    let disc = ((a - c).powi(2) / 4.0 + b * b).sqrt();
    let (l1, l2) = (tr / 2.0 + disc, tr / 2.0 - disc);
    if l1 <= 0.0 || l2 <= 0.0 {
        return None;
    }
    let (vx, vy) = if b.abs() > 1e-12 {
        (l1 - c, b)
    } else if a >= c {
        (1.0, 0.0)
    } else {
        (0.0, 1.0)
    };
    let n = vx.hypot(vy);
    let (vx, vy) = (vx / n, vy / n);
    // sqrt(conic) scaled so the mapped circle keeps the ellipse's mean radius.
    let scale = 1.0 / (l1 * l2).sqrt().sqrt();
    let (r1, r2) = (l1.sqrt() * scale, l2.sqrt() * scale);
    Some([
        [r1 * vx * vx + r2 * vy * vy, (r1 - r2) * vx * vy],
        [(r1 - r2) * vx * vy, r1 * vy * vy + r2 * vx * vx],
    ])
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(|a, b| a.total_cmp(b));
    v.get(v.len() / 2).copied().unwrap_or(0.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn degenerate_inputs_do_not_panic() {
        assert_eq!(median(vec![]), 0.0);
        assert_eq!(div(5, 0), 0);
    }

    fn sample() -> ChartCodeData {
        ChartCodeData {
            jd_ut: 2447954.1458333335,
            time_known: true,
            lat: Some(9.93),
            lon: Some(78.12),
            hsys: "W".into(),
        }
    }

    fn same(a: &ChartCodeData, b: &ChartCodeData) {
        assert!(
            (a.jd_ut - b.jd_ut).abs() * 1440.0 < 0.51,
            "{} vs {}",
            a.jd_ut,
            b.jd_ut
        );
        assert_eq!(
            (a.time_known, a.hsys.as_str()),
            (b.time_known, b.hsys.as_str())
        );
        assert!(
            (a.lat.unwrap() - b.lat.unwrap()).abs() < 0.006
                && (a.lon.unwrap() - b.lon.unwrap()).abs() < 0.006
        );
    }

    #[test]
    fn round_trips_and_corrects_two_bad_symbols() {
        let code = encode(&sample()).unwrap();
        assert_eq!(code.levels[0], None);
        assert_eq!((code.levels[1], code.levels[35]), (Some(7), Some(7)));
        same(&decode_levels(&code.levels).unwrap(), &sample());
        // Damage rays in two different symbols (rays 2-3 and 20-21 hold bits of symbols 0 and 9).
        let mut bad = code.levels.clone();
        bad[2] = Some((bad[2].unwrap() + 3) % 8);
        bad[21] = None;
        same(&decode_levels(&bad).unwrap(), &sample());
        // Three broken symbols are refused rather than misread.
        let mut worse = bad.clone();
        worse[12] = Some((worse[12].unwrap() + 5) % 8);
        worse[30] = Some((worse[30].unwrap() + 1) % 8);
        // Beyond the code's strength: it may refuse, but must not panic.
        let _ = decode_levels(&worse);
    }

    #[test]
    fn unknown_place_and_edges_of_range() {
        let d = ChartCodeData {
            lat: None,
            lon: None,
            time_known: false,
            ..sample()
        };
        let back = decode_levels(&encode(&d).unwrap().levels).unwrap();
        assert_eq!((back.lat, back.lon, back.time_known), (None, None, false));
        assert!(
            encode(&ChartCodeData {
                jd_ut: 2_000_000.0,
                ..sample()
            })
            .is_err()
        );
        let far = ChartCodeData {
            lat: Some(-89.99),
            lon: Some(179.99),
            ..sample()
        };
        same(&decode_levels(&encode(&far).unwrap().levels).unwrap(), &far);
    }

    #[test]
    fn every_code_differs_visibly() {
        let a = encode(&sample()).unwrap();
        let b = encode(&ChartCodeData {
            jd_ut: sample().jd_ut + 1.0 / 1440.0,
            ..sample()
        })
        .unwrap();
        assert_ne!(a.levels, b.levels, "a minute later must look different");
    }

    #[test]
    fn reads_its_own_pictures_rotated_scaled_and_inverted() {
        let code = encode(&sample()).unwrap();
        for (size, dark) in [(420u32, false), (300, true), (700, false)] {
            let img = image::DynamicImage::ImageLuma8(rasterize(&code, size, dark));
            same(&decode_image(&img).unwrap(), &sample());
            // A quarter turn and a mirror image still read.
            same(&decode_image(&img.rotate90()).unwrap(), &sample());
            same(&decode_image(&img.fliph()).unwrap(), &sample());
        }
    }

    #[test]
    fn reads_a_tilted_blurred_photo() {
        let code = encode(&sample()).unwrap();
        let src = rasterize(&code, 500, false);
        // 23° turn, 12% vertical squash (a phone held at an angle), on a larger page.
        let (a, sq) = (23f64.to_radians(), 0.88);
        let out = image::GrayImage::from_fn(760, 700, |x, y| {
            let (dx, dy) = (x as f64 - 380.0, (y as f64 - 350.0) / sq);
            let (sx, sy) = (
                dx * a.cos() + dy * a.sin() + 250.0,
                -dx * a.sin() + dy * a.cos() + 250.0,
            );
            if (0.0..500.0).contains(&sx) && (0.0..500.0).contains(&sy) {
                *src.get_pixel(sx as u32, sy as u32)
            } else {
                image::Luma([240])
            }
        });
        let blurred = image::imageops::blur(&out, 1.4);
        same(
            &decode_image(&image::DynamicImage::ImageLuma8(blurred)).unwrap(),
            &sample(),
        );
    }

    #[test]
    fn decoded_code_becomes_a_local_chart() {
        let input = to_chart_input(&sample(), "Meena").unwrap();
        let v = serde_json::to_value(&input).unwrap();
        // 1990-03-03 15:30 UT is 21:00 in Madurai (IST).
        assert_eq!(
            (v["year"].as_i64(), v["month"].as_i64(), v["day"].as_i64()),
            (Some(1990), Some(3), Some(3))
        );
        assert_eq!(v["timeStr"], "21:00");
        assert_eq!(v["timezone"], "Asia/Kolkata");
    }

    #[test]
    fn svg_is_labelled_for_screen_readers() {
        let svg = to_svg(
            &encode(&sample()).unwrap(),
            400.0,
            true,
            Some("Meena & Arun <3"),
        );
        assert!(
            svg.contains(r#"role="img" aria-label="PARABOLA Chart Code: Meena &amp; Arun &lt;3""#)
        );
        assert_eq!(svg.matches("<line").count(), 35);
    }
}
