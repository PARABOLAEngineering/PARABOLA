//! Live chart-wheel widget renderer: a themed, anti-aliased PNG of a saved chart or the sky now,
//! optionally bi-wheeled with live transits on the outer ring, plus a screen-reader summary and
//! a `next_change_jd` hint so OS widgets refresh only when something visibly moves.
//!
//! Mobile widgets (Android/iOS/watch) call `RenderChartWheelPng` / `RenderChartWheelTimeline`;
//! the desktop widget calls the same command with `skip_png` and paints the returned positions
//! with the Flutter `ChartWheelPainter`, so the summary text is identical on every platform.

use std::path::Path;

use chrono::Utc;
use chrono_tz::Tz;
use image::{ImageBuffer, RgbaImage};
use laminar_one::bindings::{
    SE_CHIRON, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN, SE_SUN,
    SE_TRUE_NODE, SE_URANUS, SE_VENUS,
};
use laminar_one::geom::signed_angle_diff_deg;
use serde::{Deserialize, Serialize};

use crate::analysis::{
    AnalyzedAspect, AnalyzedPlanet, FullChartAnalysis, compute_full_chart_analysis_with_sidereal,
    utc_ndt_to_jd,
};
use crate::codec::encode_base64_standard;
use crate::ops::jd_to_utc;
use laminar_one::sidereal::SiderealConfig;
use crate::stickers::{
    Color4, draw_arc_aa, draw_line_aa, draw_planet_glyph_aa, draw_text_aa, encode_png,
    fill_circle_aa, stroke_circle_aa,
};
use crate::ui_theme::{ThemePalette, find_theme_by_id, get_ui_preferences_in_root, parse_hex_rgba};
use crate::widgets::{PersonalChartResolution, WidgetConfig, resolve_personal_chart_in_root};

pub const MIN_WHEEL_PX: u32 = 120;
pub const MAX_WHEEL_PX: u32 = 1600;
const MAX_TIMELINE_FRAMES: usize = 96;
/// Major aspects drawn and summarised: (angle, orb, en, es).
const MAJORS: [(f64, f64, &str, &str); 5] = [
    (0.0, 3.0, "conjunct", "conjunción a"),
    (180.0, 3.0, "opposite", "oposición a"),
    (120.0, 3.0, "trine", "trígono a"),
    (90.0, 3.0, "square", "cuadratura a"),
    (60.0, 2.0, "sextile", "sextil a"),
];
const ASPECT_KEYS: [&str; 5] = ["Conjunction", "Opposition", "Trine", "Square", "Sextile"];

const SIGNS_EN: [&str; 12] = [
    "Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius",
    "Capricorn", "Aquarius", "Pisces",
];
const SIGNS_ES: [&str; 12] = [
    "Aries", "Tauro", "Géminis", "Cáncer", "Leo", "Virgo", "Libra", "Escorpio", "Sagitario",
    "Capricornio", "Acuario", "Piscis",
];

fn wheel_bodies() -> Vec<i32> {
    [
        SE_SUN, SE_MOON, SE_MERCURY, SE_VENUS, SE_MARS, SE_JUPITER, SE_SATURN, SE_URANUS,
        SE_NEPTUNE, SE_PLUTO, SE_TRUE_NODE, SE_CHIRON,
    ]
    .into_iter()
    .map(|b| b as i32)
    .collect()
}

fn body_label(id: i32, es: bool) -> &'static str {
    let (en, sp) = match id {
        0 => ("Sun", "Sol"),
        1 => ("Moon", "Luna"),
        2 => ("Mercury", "Mercurio"),
        3 => ("Venus", "Venus"),
        4 => ("Mars", "Marte"),
        5 => ("Jupiter", "Júpiter"),
        6 => ("Saturn", "Saturno"),
        7 => ("Uranus", "Urano"),
        8 => ("Neptune", "Neptuno"),
        9 => ("Pluto", "Plutón"),
        10 | 11 => ("North Node", "Nodo Norte"),
        15 => ("Chiron", "Quirón"),
        _ => ("Body", "Cuerpo"),
    };
    if es { sp } else { en }
}

fn default_size() -> u32 {
    600
}
fn default_true() -> bool {
    true
}

/// What to draw. `now_sky` (or no `case_id`) draws the sky at `jd_ut`; otherwise the saved chart,
/// with `transits` adding the outer live ring.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ChartWheelRequest {
    #[serde(default)]
    pub case_id: Option<String>,
    #[serde(default)]
    pub chart_id: Option<String>,
    #[serde(default)]
    pub now_sky: bool,
    #[serde(default)]
    pub transits: bool,
    #[serde(default)]
    pub jd_ut: Option<f64>,
    #[serde(default = "default_size")]
    pub size: u32,
    /// A theme id (builtin light/dark or the user's); `None` = the active app theme.
    #[serde(default)]
    pub theme: Option<String>,
    /// Leave the disc unfilled (the host draws its own background).
    #[serde(default)]
    pub transparent: bool,
    #[serde(default = "default_true")]
    pub aspects: bool,
    /// Return positions + summary only (the desktop widget paints with Flutter).
    #[serde(default)]
    pub skip_png: bool,
    /// "sky_only_when_locked" (default) | "always_allow_natal" | "sky_only".
    #[serde(default)]
    pub privacy_mode: Option<String>,
    /// "en" (default) or "es" for the accessibility summary.
    #[serde(default)]
    pub lang: Option<String>,
}

impl Default for ChartWheelRequest {
    fn default() -> Self {
        serde_json::from_str("{}").expect("all fields default")
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ChartWheelFrame {
    /// Empty when `skip_png`.
    pub png_base64: String,
    pub size: u32,
    pub summary: String,
    pub generated_jd: f64,
    /// When something on the wheel will have moved a visible amount; `None` for a static chart.
    pub next_change_jd: Option<f64>,
    pub title: String,
    pub is_bi_wheel: bool,
    pub has_houses: bool,
    /// The saved chart was withheld by the vault lock; the sky now is shown instead.
    pub vault_locked: bool,
    pub planets: Vec<AnalyzedPlanet>,
    pub cusps: Vec<f64>,
    pub asc: Option<f64>,
    pub mc: Option<f64>,
    pub aspects: Vec<AnalyzedAspect>,
    pub transit_planets: Vec<AnalyzedPlanet>,
    /// `bodyA` = inner (natal) body, `bodyB` = transiting body.
    pub cross_aspects: Vec<AnalyzedAspect>,
}

struct Inner {
    title: String,
    is_sky: bool,
    vault_locked: bool,
    jd: f64,
    lat: f64,
    lon: f64,
    hsys: String,
    has_houses: bool,
    sid: Option<i32>,
    sid_cfg: Option<SiderealConfig>,
    place: String,
    tz: String,
}

fn resolve_inner(vault_root: &Path, req: &ChartWheelRequest) -> Inner {
    let prefs = get_ui_preferences_in_root(vault_root);
    let (has_loc, lat, lon, place, tz) = match prefs.user_location {
        Some(ref ul) => (
            ul.source != "fallback" && !ul.location_name.is_empty(),
            ul.lat,
            ul.lon,
            ul.location_name.clone(),
            ul.timezone.clone(),
        ),
        None => (false, 51.4779, -0.0015, String::new(), "UTC".to_string()),
    };
    let sky = |vault_locked: bool| Inner {
        title: String::new(),
        is_sky: true,
        vault_locked,
        jd: 0.0,
        lat,
        lon,
        hsys: prefs.default_chart_settings.house_system.clone(),
        has_houses: has_loc,
        sid: None,
        sid_cfg: None,
        place: if has_loc { place.clone() } else { String::new() },
        tz: tz.clone(),
    };
    let case_id = req.case_id.as_deref().map(str::trim).unwrap_or("");
    if req.now_sky || case_id.is_empty() {
        return sky(false);
    }
    let mut cfg = match WidgetConfig::from_preset("daily_sky_pulse") {
        Some(c) => c,
        None => return sky(false),
    };
    cfg.case_id = Some(case_id.to_string());
    cfg.chart_id = req.chart_id.clone();
    if let Some(ref pm) = req.privacy_mode {
        cfg.privacy_mode = pm.clone();
    }
    let cfg = cfg.sanitized();
    match resolve_personal_chart_in_root(vault_root, &cfg) {
        PersonalChartResolution::Resolved { case_title, chart } => {
            let located = chart.location_known && chart.lat.is_some() && chart.lon.is_some();
            let title = if chart.role == "natal" || chart.label.trim().is_empty() {
                case_title
            } else {
                format!("{case_title} ({})", chart.label.trim())
            };
            Inner {
                title,
                is_sky: false,
                vault_locked: false,
                jd: chart.jd_ut,
                lat: chart.lat.unwrap_or(0.0),
                lon: chart.lon.unwrap_or(0.0),
                hsys: chart.hsys.clone(),
                has_houses: chart.has_houses && located,
                sid: chart.sidereal_ayanamsa,
                sid_cfg: chart.sidereal_config.clone(),
                place: chart.location_name.clone().unwrap_or_default(),
                tz,
            }
        }
        PersonalChartResolution::VaultLockedRedacted { .. } => sky(true),
        PersonalChartResolution::NoneRequested => sky(false),
    }
}

fn analyse(jd: f64, inner: &Inner) -> Result<FullChartAnalysis, String> {
    compute_full_chart_analysis_with_sidereal(
        jd,
        inner.lat,
        inner.lon,
        &inner.hsys,
        inner.sid,
        inner.sid_cfg.as_ref(),
        &wheel_bodies(),
    )
}

/// Transit-to-natal major aspects, tightest first.
fn cross_aspects(natal: &[AnalyzedPlanet], transit: &[AnalyzedPlanet]) -> Vec<AnalyzedAspect> {
    let mut out = Vec::new();
    for t in transit {
        for n in natal {
            let sep = signed_angle_diff_deg(t.lon, n.lon).abs();
            for (i, (angle, orb, _, _)) in MAJORS.iter().enumerate() {
                let o = (sep - angle).abs();
                let max_orb = if t.id == SE_MOON as i32 { orb + 1.0 } else { *orb };
                if o <= max_orb {
                    let later = signed_angle_diff_deg(t.lon + t.speed_lon * 0.01, n.lon).abs();
                    out.push(AnalyzedAspect {
                        body_a: n.name.clone(),
                        body_b: t.name.clone(),
                        aspect_name: ASPECT_KEYS[i].to_string(),
                        exact_angle: *angle,
                        orb_deg: o,
                        is_applying: (later - angle).abs() < o,
                    });
                }
            }
        }
    }
    out.sort_by(|a, b| a.orb_deg.total_cmp(&b.orb_deg));
    out
}

fn local_hm(jd: f64, tz: &str) -> String {
    let utc = jd_to_utc(jd).and_utc();
    match tz.trim().parse::<Tz>() {
        Ok(z) if z != chrono_tz::UTC => utc.with_timezone(&z).format("%H:%M").to_string(),
        _ => format!("{} UTC", utc.format("%H:%M")),
    }
}

fn placement(p: &AnalyzedPlanet, es: bool) -> String {
    let sign = if es { SIGNS_ES } else { SIGNS_EN }[(p.sign_index as usize).min(11)];
    let name = body_label(p.id, es);
    match (p.is_retrograde && p.id != 10 && p.id != 11, es) {
        (true, false) => format!("{name} retrograde in {sign}"),
        (true, true) => format!("{name} retrógrado en {sign}"),
        (false, false) => format!("{name} in {sign}"),
        (false, true) => format!("{name} en {sign}"),
    }
}

fn summary_text(
    inner: &Inner,
    jd: f64,
    planets: &[AnalyzedPlanet],
    asc: Option<f64>,
    transit: &[AnalyzedPlanet],
    cross: &[AnalyzedAspect],
    es: bool,
) -> String {
    let mut s = String::new();
    if inner.vault_locked {
        s.push_str(if es {
            "Bóveda bloqueada; se muestra el cielo actual. "
        } else {
            "Vault locked; showing the sky now. "
        });
    }
    let time = local_hm(jd, &inner.tz);
    let bi = !transit.is_empty();
    s.push_str(&match (inner.is_sky, bi, es) {
        (true, _, false) if inner.place.is_empty() => format!("Sky now at {time}"),
        (true, _, false) => format!("Sky now at {time} for {}", inner.place),
        (true, _, true) if inner.place.is_empty() => format!("Cielo ahora a las {time}"),
        (true, _, true) => format!("Cielo ahora a las {time} en {}", inner.place),
        (false, true, false) => format!("Natal chart of {} with transits for {time}", inner.title),
        (false, true, true) => format!("Carta natal de {} con tránsitos de las {time}", inner.title),
        (false, false, false) => format!("Natal chart of {}", inner.title),
        (false, false, true) => format!("Carta natal de {}", inner.title),
    });
    s.push_str(": ");
    let mut parts: Vec<String> = Vec::new();
    if bi {
        let by_name = |n: &str, list: &[AnalyzedPlanet]| list.iter().find(|p| p.name == n).cloned();
        for a in cross.iter().take(5) {
            let (Some(t), Some(n)) = (by_name(&a.body_b, transit), by_name(&a.body_a, planets)) else {
                continue;
            };
            let idx = ASPECT_KEYS.iter().position(|k| *k == a.aspect_name).unwrap_or(0);
            let (_, _, en_w, es_w) = MAJORS[idx];
            parts.push(if es {
                format!("{} {es_w} {} natal", placement(&t, true), body_label(n.id, true))
            } else {
                format!("{} {en_w} natal {}", placement(&t, false), body_label(n.id, false))
            });
        }
        if parts.is_empty() {
            parts.push(
                if es { "ningún tránsito cercano" } else { "no close transits" }.to_string(),
            );
        }
    } else {
        parts.extend(planets.iter().map(|p| placement(p, es)));
        if let Some(a) = asc {
            let sign = if es { SIGNS_ES } else { SIGNS_EN }[((a.rem_euclid(360.0) / 30.0) as usize).min(11)];
            parts.push(if es { format!("Ascendente en {sign}") } else { format!("Ascendant in {sign}") });
        }
    }
    s.push_str(&parts.join(", "));
    s.push('.');
    s
}

// ─── Geometry & palette ──────────────────────────────────────────────────────

struct Pal {
    bg: Color4,
    surface: Color4,
    line: Color4,
    text: Color4,
    muted: Color4,
    primary: Color4,
    transit: Color4,
    warn: Color4,
    elements: [Color4; 4],
    aspects: [Color4; 5],
}

fn hex(s: &str, fb: Color4) -> Color4 {
    match parse_hex_rgba(s) {
        Ok((a, r, g, b)) => Color4::rgba(r, g, b, a),
        Err(_) => fb,
    }
}

fn palette(t: &ThemePalette) -> Pal {
    let text = hex(&t.text, Color4::rgb(240, 240, 240));
    Pal {
        bg: hex(&t.background, Color4::rgb(14, 17, 27)),
        surface: hex(&t.surface, Color4::rgb(22, 27, 43)),
        line: hex(&t.border, text.with_alpha(0.4)),
        text,
        muted: hex(&t.text_muted, text.with_alpha(0.7)),
        primary: hex(&t.primary, text),
        transit: hex(&t.gold, text),
        warn: hex(&t.warning, text),
        elements: [
            hex(&t.fire_element, text),
            hex(&t.earth_element, text),
            hex(&t.air_element, text),
            hex(&t.water_element, text),
        ],
        aspects: [
            hex(&t.aspect_conjunction, text),
            hex(&t.aspect_opposition, text),
            hex(&t.aspect_trine, text),
            hex(&t.aspect_square, text),
            hex(&t.aspect_sextile, text),
        ],
    }
}

/// Spreads sorted longitudes so neighbours are at least `min_sep` degrees apart (display only).
fn spread(lons: &[f64], min_sep: f64) -> Vec<f64> {
    let n = lons.len();
    let mut order: Vec<usize> = (0..n).collect();
    order.sort_by(|&a, &b| lons[a].total_cmp(&lons[b]));
    let mut pos: Vec<f64> = order.iter().map(|&i| lons[i]).collect();
    if n < 2 || min_sep * n as f64 >= 360.0 {
        return lons.to_vec();
    }
    for _ in 0..40 {
        let mut moved = false;
        for k in 0..n {
            let j = (k + 1) % n;
            let gap = (pos[j] - pos[k]).rem_euclid(360.0);
            if gap < min_sep {
                let push = (min_sep - gap) * 0.5 + 1e-6;
                pos[k] -= push;
                pos[j] += push;
                moved = true;
            }
        }
        if !moved {
            break;
        }
    }
    let mut out = vec![0.0; n];
    for (k, &i) in order.iter().enumerate() {
        out[i] = pos[k].rem_euclid(360.0);
    }
    out
}

/// Vector zodiac-sign glyphs (the stroke font has none), unit box ±r around (cx, cy).
fn draw_sign_glyph(img: &mut RgbaImage, idx: usize, cx: f32, cy: f32, r: f32, c: Color4) {
    let w = (r * 0.17).max(1.1);
    let p = |x: f32, y: f32| (cx + x * r, cy + y * r);
    let l = |img: &mut RgbaImage, a: (f32, f32), b: (f32, f32)| draw_line_aa(img, a.0, a.1, b.0, b.1, w, c);
    let arc = |img: &mut RgbaImage, x: f32, y: f32, rr: f32, s: f32, e: f32| {
        draw_arc_aa(img, cx + x * r, cy + y * r, rr * r, s, e, w, c)
    };
    match idx {
        0 => {
            arc(img, -0.38, -0.25, 0.38, 160.0, 360.0);
            arc(img, 0.38, -0.25, 0.38, 180.0, 380.0);
            l(img, p(0.0, -0.25), p(0.0, 0.85));
        }
        1 => {
            stroke_circle_aa(img, cx, cy + 0.3 * r, 0.42 * r, w, c);
            arc(img, 0.0, -0.55, 0.55, 15.0, 165.0);
        }
        2 => {
            l(img, p(-0.35, -0.65), p(-0.35, 0.65));
            l(img, p(0.35, -0.65), p(0.35, 0.65));
            l(img, p(-0.75, -0.75), p(0.75, -0.75));
            l(img, p(-0.75, 0.75), p(0.75, 0.75));
        }
        3 => {
            stroke_circle_aa(img, cx - 0.45 * r, cy - 0.25 * r, 0.2 * r, w, c);
            stroke_circle_aa(img, cx + 0.45 * r, cy + 0.25 * r, 0.2 * r, w, c);
            arc(img, 0.1, 0.2, 0.7, 200.0, 320.0);
            arc(img, -0.1, -0.2, 0.7, 20.0, 140.0);
        }
        4 => {
            stroke_circle_aa(img, cx - 0.42 * r, cy + 0.35 * r, 0.24 * r, w, c);
            arc(img, 0.02, -0.2, 0.42, 160.0, 380.0);
            l(img, p(0.41, -0.06), p(0.22, 0.55));
            arc(img, 0.47, 0.55, 0.25, 90.0, 180.0);
        }
        5 | 7 => {
            l(img, p(-0.75, -0.45), p(-0.75, 0.7));
            l(img, p(-0.25, -0.35), p(-0.25, 0.7));
            l(img, p(0.25, -0.35), p(0.25, 0.7));
            arc(img, -0.5, -0.35, 0.25, 180.0, 360.0);
            arc(img, 0.0, -0.35, 0.25, 180.0, 360.0);
            if idx == 5 {
                l(img, p(0.25, 0.45), p(0.75, -0.1));
                l(img, p(0.75, -0.1), p(0.5, 0.9));
            } else {
                l(img, p(0.25, 0.7), p(0.8, 0.15));
                l(img, p(0.8, 0.15), p(0.5, 0.15));
                l(img, p(0.8, 0.15), p(0.8, 0.45));
            }
        }
        6 => {
            l(img, p(-0.8, 0.6), p(0.8, 0.6));
            l(img, p(-0.8, 0.2), p(-0.36, 0.2));
            l(img, p(0.36, 0.2), p(0.8, 0.2));
            arc(img, 0.0, 0.05, 0.38, 160.0, 380.0);
        }
        8 => {
            l(img, p(-0.7, 0.7), p(0.7, -0.7));
            l(img, p(0.7, -0.7), p(0.15, -0.7));
            l(img, p(0.7, -0.7), p(0.7, -0.15));
            l(img, p(-0.5, -0.1), p(0.1, 0.5));
        }
        9 => {
            l(img, p(-0.8, -0.5), p(-0.45, 0.4));
            l(img, p(-0.45, 0.4), p(-0.1, -0.5));
            l(img, p(-0.1, -0.5), p(0.12, 0.55));
            stroke_circle_aa(img, cx + 0.38 * r, cy + 0.4 * r, 0.25 * r, w, c);
            l(img, p(0.12, 0.55), p(0.0, 0.85));
        }
        10 => {
            for y in [-0.22f32, 0.28] {
                let xs = [-0.8f32, -0.4, 0.0, 0.4, 0.8];
                for k in 0..4 {
                    let y0 = if k % 2 == 0 { y + 0.18 } else { y - 0.18 };
                    let y1 = if k % 2 == 0 { y - 0.18 } else { y + 0.18 };
                    l(img, p(xs[k], y0), p(xs[k + 1], y1));
                }
            }
        }
        _ => {
            arc(img, -1.05, 0.0, 0.75, -50.0, 50.0);
            arc(img, 1.05, 0.0, 0.75, 130.0, 230.0);
            l(img, p(-0.55, 0.0), p(0.55, 0.0));
        }
    }
}

fn draw_body_glyph(img: &mut RgbaImage, id: i32, cx: f32, cy: f32, r: f32, c: Color4) {
    if id == 10 || id == 11 {
        // North node: horseshoe opening down with end loops.
        let w = (r * 0.18).max(1.2);
        draw_arc_aa(img, cx, cy - 0.1 * r, 0.48 * r, 180.0, 360.0, w, c);
        draw_line_aa(img, cx - 0.48 * r, cy - 0.1 * r, cx - 0.48 * r, cy + 0.35 * r, w, c);
        draw_line_aa(img, cx + 0.48 * r, cy - 0.1 * r, cx + 0.48 * r, cy + 0.35 * r, w, c);
        stroke_circle_aa(img, cx - 0.48 * r, cy + 0.52 * r, 0.16 * r, w, c);
        stroke_circle_aa(img, cx + 0.48 * r, cy + 0.52 * r, 0.16 * r, w, c);
    } else {
        draw_planet_glyph_aa(img, id, cx, cy, r, c);
    }
}

struct Ring {
    tick_r: f32,
    glyph_r: f32,
    glyph_size: f32,
}

fn draw_planet_ring(
    img: &mut RgbaImage,
    planets: &[AnalyzedPlanet],
    ring: &Ring,
    c: Color4,
    pal: &Pal,
    ang: &dyn Fn(f64) -> f32,
    center: (f32, f32),
    show_rx: bool,
) {
    let (cx, cy) = center;
    let min_sep = ((ring.glyph_size * 2.3) / ring.glyph_r).to_degrees() as f64;
    let lons: Vec<f64> = planets.iter().map(|p| p.lon).collect();
    let shown = spread(&lons, min_sep);
    let tick = (ring.glyph_size * 0.5).max(2.0);
    let dir = if ring.glyph_r > ring.tick_r { 1.0 } else { -1.0 };
    for (p, &disp) in planets.iter().zip(&shown) {
        let a = ang(p.lon);
        let (ca, sa) = (a.cos(), a.sin());
        draw_line_aa(
            img,
            cx + ring.tick_r * ca,
            cy + ring.tick_r * sa,
            cx + (ring.tick_r + dir * tick) * ca,
            cy + (ring.tick_r + dir * tick) * sa,
            (ring.glyph_size * 0.14).max(1.0),
            c,
        );
        let d = ang(disp);
        let (gx, gy) = (cx + ring.glyph_r * d.cos(), cy + ring.glyph_r * d.sin());
        draw_body_glyph(img, p.id, gx, gy, ring.glyph_size, c);
        if show_rx && p.is_retrograde && p.id != 10 && p.id != 11 {
            let rs = ring.glyph_size * 0.62;
            draw_text_aa(img, "R", gx + ring.glyph_size * 0.85, gy + ring.glyph_size * 0.15, rs, pal.warn, false);
        }
    }
}

fn render_png(
    size: u32,
    pal: &Pal,
    transparent: bool,
    natal: &FullChartAnalysis,
    has_houses: bool,
    transit: Option<&[AnalyzedPlanet]>,
    inner_aspects: &[AnalyzedAspect],
    cross: &[AnalyzedAspect],
    draw_aspects: bool,
) -> Result<Vec<u8>, String> {
    let mut img: RgbaImage = ImageBuffer::new(size, size);
    let s = size as f32;
    let (cx, cy) = (s * 0.5, s * 0.5);
    let r = s * 0.5 - (s * 0.01).max(1.5);
    let thin = (s / 600.0).max(0.8);
    let anchor = if has_houses { natal.asc } else { 0.0 };
    let ang = move |lon: f64| ((180.0 + anchor - lon).rem_euclid(360.0) as f32).to_radians();
    let bi = transit.is_some();
    // Radii (fractions of r): zodiac band, inner planet ring, aspect hub.
    let (z_out, z_in, p_in) = if bi { (0.85, 0.71, 0.50) } else { (1.0, 0.84, 0.60) };

    if !transparent {
        fill_circle_aa(&mut img, cx, cy, r, pal.bg);
    }
    // Zodiac band
    let band_mid = r * (z_out + z_in) * 0.5;
    let band_w = r * (z_out - z_in);
    stroke_circle_aa(&mut img, cx, cy, band_mid, band_w, pal.surface.with_alpha(0.9));
    for rad in [z_out, z_in, p_in] {
        stroke_circle_aa(&mut img, cx, cy, r * rad, thin, pal.line);
    }
    if bi {
        stroke_circle_aa(&mut img, cx, cy, r, thin, pal.line);
    }
    let sign_r = (band_w * 0.30).max(4.0);
    for i in 0..12 {
        let a = ang(i as f64 * 30.0);
        draw_line_aa(
            &mut img,
            cx + r * z_in * a.cos(),
            cy + r * z_in * a.sin(),
            cx + r * z_out * a.cos(),
            cy + r * z_out * a.sin(),
            thin,
            pal.line,
        );
        let m = ang(i as f64 * 30.0 + 15.0);
        draw_sign_glyph(&mut img, i, cx + band_mid * m.cos(), cy + band_mid * m.sin(), sign_r, pal.elements[i % 4]);
    }
    if size >= 300 {
        for d in (0..360).step_by(5) {
            if d % 30 == 0 {
                continue;
            }
            let a = ang(d as f64);
            let len = band_w * if d % 10 == 0 { 0.16 } else { 0.09 };
            let r0 = r * z_in;
            draw_line_aa(&mut img, cx + r0 * a.cos(), cy + r0 * a.sin(), cx + (r0 + len) * a.cos(), cy + (r0 + len) * a.sin(), thin * 0.8, pal.muted.with_alpha(0.7));
        }
    }

    // Houses & angles
    if has_houses && natal.cusps.len() >= 13 {
        for i in 1..=12 {
            let a = ang(natal.cusps[i]);
            let angle = matches!(i, 1 | 4 | 7 | 10);
            draw_line_aa(
                &mut img,
                cx + r * p_in * a.cos(),
                cy + r * p_in * a.sin(),
                cx + r * z_in * a.cos(),
                cy + r * z_in * a.sin(),
                if angle { thin * 2.2 } else { thin },
                if angle { pal.primary } else { pal.line },
            );
        }
        if size >= 300 {
            let lab = r * 0.045;
            for (txt, lon) in [("AC", natal.asc), ("MC", natal.mc)] {
                let a = ang(lon + 4.0);
                let rr = r * (p_in + 0.05);
                draw_text_aa(&mut img, txt, cx + rr * a.cos(), cy + rr * a.sin() - lab * 0.5, lab, pal.primary, true);
            }
        }
    }

    // Aspect chords
    if draw_aspects && size >= 200 {
        let hub = r * p_in;
        let lon_of = |name: &str, list: &[AnalyzedPlanet]| list.iter().find(|p| p.name == name).map(|p| p.lon);
        let chord = |img: &mut RgbaImage, la: f64, lb: f64, name: &str, orb: f64| {
            let k = ASPECT_KEYS.iter().position(|n| *n == name).unwrap_or(0);
            if k == 0 {
                return; // conjunctions have no chord
            }
            let (a, b) = (ang(la), ang(lb));
            let alpha = if orb < 1.0 { 0.85 } else { 0.5 };
            draw_line_aa(img, cx + hub * a.cos(), cy + hub * a.sin(), cx + hub * b.cos(), cy + hub * b.sin(), thin * 1.2, pal.aspects[k].with_alpha(alpha));
        };
        if let Some(tr) = transit {
            for asp in cross.iter().take(12) {
                if let (Some(a), Some(b)) = (lon_of(&asp.body_a, &natal.planets), lon_of(&asp.body_b, tr)) {
                    chord(&mut img, a, b, &asp.aspect_name, asp.orb_deg);
                }
            }
        } else {
            for asp in inner_aspects.iter().filter(|a| ASPECT_KEYS.contains(&a.aspect_name.as_str())).take(24) {
                if let (Some(a), Some(b)) = (lon_of(&asp.body_a, &natal.planets), lon_of(&asp.body_b, &natal.planets)) {
                    chord(&mut img, a, b, &asp.aspect_name, asp.orb_deg);
                }
            }
        }
    }

    let center = (cx, cy);
    let show_rx = size >= 360;
    let inner_ring = Ring {
        tick_r: r * z_in,
        glyph_r: r * (z_in + p_in) * 0.5,
        glyph_size: (r * if bi { 0.042 } else { 0.05 }).max(5.0),
    };
    draw_planet_ring(&mut img, &natal.planets, &inner_ring, pal.text, pal, &ang, center, show_rx);
    if let Some(tr) = transit {
        let outer = Ring { tick_r: r * z_out, glyph_r: r * 0.925, glyph_size: (r * 0.042).max(5.0) };
        draw_planet_ring(&mut img, tr, &outer, pal.transit, pal, &ang, center, show_rx);
    }
    encode_png(&img)
}

// ─── Public API ──────────────────────────────────────────────────────────────

fn frame_at(vault_root: &Path, req: &ChartWheelRequest, inner: &Inner, jd: f64) -> Result<ChartWheelFrame, String> {
    if !jd.is_finite() {
        return Err("Chart wheel Julian Date must be finite".to_string());
    }
    let size = req.size.clamp(MIN_WHEEL_PX, MAX_WHEEL_PX);
    let es = req.lang.as_deref().is_some_and(|l| l.starts_with("es"));
    let natal = analyse(if inner.is_sky { jd } else { inner.jd }, inner)?;
    let bi = req.transits && !inner.is_sky;
    let transit = if bi { Some(analyse(jd, inner)?.planets) } else { None };
    let cross = transit.as_deref().map(|t| cross_aspects(&natal.planets, t)).unwrap_or_default();
    let asc = inner.has_houses.then_some(natal.asc);
    let summary = summary_text(inner, jd, &natal.planets, asc, transit.as_deref().unwrap_or(&[]), &cross, es);

    // Refresh when the fastest drawn moving point shifts ~1.5 px at its ring (≥ 0.25°).
    let moving: &[AnalyzedPlanet] = match (&transit, inner.is_sky) {
        (Some(t), _) => t,
        (None, true) => &natal.planets,
        (None, false) => &[],
    };
    let ring_px = size as f32 * 0.5 * if bi { 0.925 } else { 0.72 };
    let threshold = ((1.5 / ring_px).to_degrees() as f64).max(0.25);
    let mut fastest = moving.iter().map(|p| p.speed_lon.abs()).fold(0.0f64, f64::max);
    if inner.is_sky && inner.has_houses {
        fastest = fastest.max(361.0); // shortcut: mean ASC rate; true rate varies ~0.5x–2x with latitude
    }
    let next_change_jd = (fastest > 0.0).then(|| jd + (threshold / fastest).clamp(60.0 / 86400.0, 1.0));

    let png_base64 = if req.skip_png {
        String::new()
    } else {
        let theme = req
            .theme
            .as_deref()
            .and_then(find_theme_by_id)
            .unwrap_or_else(|| get_ui_preferences_in_root(vault_root).active_theme);
        let png = render_png(
            size,
            &palette(&theme),
            req.transparent,
            &natal,
            inner.has_houses,
            transit.as_deref(),
            &natal.aspects,
            &cross,
            req.aspects,
        )?;
        encode_base64_standard(&png)
    };
    let title = if inner.is_sky {
        if es { "Cielo ahora".to_string() } else { "Sky now".to_string() }
    } else {
        inner.title.clone()
    };
    Ok(ChartWheelFrame {
        png_base64,
        size,
        summary,
        generated_jd: jd,
        next_change_jd,
        title,
        is_bi_wheel: bi,
        has_houses: inner.has_houses,
        vault_locked: inner.vault_locked,
        cusps: if inner.has_houses { natal.cusps.clone() } else { Vec::new() },
        asc,
        mc: inner.has_houses.then_some(natal.mc),
        aspects: if req.aspects { natal.aspects } else { Vec::new() },
        planets: natal.planets,
        transit_planets: transit.unwrap_or_default(),
        cross_aspects: if req.aspects { cross } else { Vec::new() },
    })
}

fn now_jd() -> f64 {
    utc_ndt_to_jd(Utc::now().naive_utc())
}

pub fn render_chart_wheel_in_root(vault_root: &Path, req: &ChartWheelRequest) -> Result<ChartWheelFrame, String> {
    let inner = resolve_inner(vault_root, req);
    frame_at(vault_root, req, &inner, req.jd_ut.unwrap_or_else(now_jd))
}

pub fn render_chart_wheel(req: &ChartWheelRequest) -> Result<ChartWheelFrame, String> {
    render_chart_wheel_in_root(&crate::ui_theme::resolve_vault_root_dir(), req)
}

/// Frames for an OS widget timeline: at explicit `jds`, or `count` frames from `req.jd_ut`/now,
/// `step_minutes` apart, or (no step) chained on each frame's `next_change_jd`.
pub fn render_chart_wheel_timeline_in_root(
    vault_root: &Path,
    req: &ChartWheelRequest,
    jds: Option<&[f64]>,
    count: Option<u32>,
    step_minutes: Option<f64>,
) -> Result<Vec<ChartWheelFrame>, String> {
    let inner = resolve_inner(vault_root, req);
    if let Some(list) = jds {
        return list.iter().take(MAX_TIMELINE_FRAMES).map(|&jd| frame_at(vault_root, req, &inner, jd)).collect();
    }
    let n = (count.unwrap_or(12) as usize).clamp(1, MAX_TIMELINE_FRAMES);
    let step = step_minutes.filter(|m| m.is_finite() && *m > 0.0).map(|m| m.max(1.0) / 1440.0);
    let mut jd = req.jd_ut.unwrap_or_else(now_jd);
    let mut out = Vec::with_capacity(n);
    for _ in 0..n {
        let f = frame_at(vault_root, req, &inner, jd)?;
        let next = match step {
            Some(s) => Some(jd + s),
            None => f.next_change_jd,
        };
        out.push(f);
        match next {
            Some(nj) => jd = nj,
            None => break, // static chart: one frame is the whole timeline
        }
    }
    Ok(out)
}

pub fn render_chart_wheel_timeline(
    req: &ChartWheelRequest,
    jds: Option<&[f64]>,
    count: Option<u32>,
    step_minutes: Option<f64>,
) -> Result<Vec<ChartWheelFrame>, String> {
    render_chart_wheel_timeline_in_root(&crate::ui_theme::resolve_vault_root_dir(), req, jds, count, step_minutes)
}

// ─── Desktop chart-widget configs (vault/widgets/desktop_wheels.json) ───────────

fn default_px() -> u32 {
    360
}
fn default_opacity() -> f64 {
    1.0
}
fn default_refresh() -> String {
    "live".to_string()
}
fn default_refresh_seconds() -> u32 {
    60
}
fn default_anchor() -> String {
    "top_right".to_string()
}
fn default_margin() -> i32 {
    48
}

/// One desktop widget window (its own process: `--parabola-widget=<id>`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopChartWidget {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub case_id: Option<String>,
    #[serde(default)]
    pub chart_id: Option<String>,
    #[serde(default = "default_true")]
    pub transits: bool,
    #[serde(default = "default_true")]
    pub aspects: bool,
    #[serde(default = "default_px")]
    pub size_px: u32,
    #[serde(default = "default_opacity")]
    pub opacity: f64,
    /// "live" | "interval"
    #[serde(default = "default_refresh")]
    pub refresh: String,
    #[serde(default = "default_refresh_seconds")]
    pub refresh_seconds: u32,
    /// "top_left" | "top_right" | "bottom_left" | "bottom_right" | "center"
    #[serde(default = "default_anchor")]
    pub anchor: String,
    #[serde(default = "default_margin")]
    pub margin_x: i32,
    #[serde(default = "default_margin")]
    pub margin_y: i32,
    /// Monitor index; `None` = the primary monitor.
    #[serde(default)]
    pub monitor: Option<i32>,
    #[serde(default)]
    pub theme: Option<String>,
}

impl DesktopChartWidget {
    pub fn sanitized(mut self) -> Self {
        self.id = self.id.trim().chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-').collect();
        if self.id.is_empty() {
            self.id = format!("desk_{}", Utc::now().timestamp_millis());
        }
        self.size_px = self.size_px.clamp(MIN_WHEEL_PX, MAX_WHEEL_PX);
        self.opacity = if self.opacity.is_finite() { self.opacity.clamp(0.2, 1.0) } else { 1.0 };
        if self.refresh != "interval" {
            self.refresh = "live".to_string();
        }
        self.refresh_seconds = self.refresh_seconds.clamp(5, 86_400);
        if !matches!(self.anchor.as_str(), "top_left" | "top_right" | "bottom_left" | "bottom_right" | "center") {
            self.anchor = default_anchor();
        }
        self.margin_x = self.margin_x.clamp(0, 10_000);
        self.margin_y = self.margin_y.clamp(0, 10_000);
        self.case_id = self.case_id.filter(|c| !c.trim().is_empty());
        self
    }
}

#[derive(Default, Serialize, Deserialize)]
struct DesktopWidgetFile {
    #[serde(default)]
    widgets: Vec<DesktopChartWidget>,
}

fn desktop_file(vault_root: &Path) -> std::path::PathBuf {
    vault_root.join("widgets").join("desktop_wheels.json")
}

pub fn list_desktop_chart_widgets_in_root(vault_root: &Path) -> Vec<DesktopChartWidget> {
    std::fs::read_to_string(desktop_file(vault_root))
        .ok()
        .and_then(|raw| serde_json::from_str::<DesktopWidgetFile>(&raw).ok())
        .map(|f| f.widgets)
        .unwrap_or_default()
}

fn write_desktop_widgets(vault_root: &Path, widgets: Vec<DesktopChartWidget>) -> Result<(), String> {
    let path = desktop_file(vault_root);
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| format!("Failed creating widgets dir: {e}"))?;
    }
    let raw = serde_json::to_string_pretty(&DesktopWidgetFile { widgets }).map_err(|e| e.to_string())?;
    std::fs::write(path, raw).map_err(|e| format!("Failed writing desktop widgets: {e}"))
}

pub fn save_desktop_chart_widget_in_root(vault_root: &Path, w: DesktopChartWidget) -> Result<DesktopChartWidget, String> {
    let clean = w.sanitized();
    let mut all = list_desktop_chart_widgets_in_root(vault_root);
    match all.iter_mut().find(|x| x.id == clean.id) {
        Some(slot) => *slot = clean.clone(),
        None => all.push(clean.clone()),
    }
    write_desktop_widgets(vault_root, all)?;
    Ok(clean)
}

pub fn delete_desktop_chart_widget_in_root(vault_root: &Path, id: &str) -> Result<bool, String> {
    let mut all = list_desktop_chart_widgets_in_root(vault_root);
    let before = all.len();
    all.retain(|w| w.id != id);
    if all.len() == before {
        return Ok(false);
    }
    write_desktop_widgets(vault_root, all)?;
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cases::{CaseChartInput, create_case_in_dir, upsert_case_chart_in_dir};
    use std::path::PathBuf;

    const JD: f64 = 2461385.0; // 2026-12-16 12:00 UT

    struct Tmp(PathBuf);
    impl Tmp {
        fn new(tag: &str) -> Self {
            let p = std::env::temp_dir().join(format!("parabola_wheel_{tag}_{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&p);
            std::fs::create_dir_all(&p).unwrap();
            Self(p)
        }
    }
    impl Drop for Tmp {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn with_case(tmp: &Tmp) -> String {
        let dir = tmp.0.join("cases");
        let c = create_case_in_dir(&dir, "Ada".into(), "person", "", vec![], None, None).unwrap();
        upsert_case_chart_in_dir(
            &dir,
            &c.id,
            CaseChartInput {
                id: Some("natal_1".into()),
                label: "Birth".into(),
                role: "natal".into(),
                year: 1990,
                month: Some(4),
                day: Some(18),
                time_type: "EXACT".into(),
                time_str: Some("12:00".into()),
                location_name: Some("London, GB".into()),
                timezone: Some("Europe/London".into()),
                lat: Some(51.5),
                lon: Some(-0.12),
                hsys: "P".into(),
                jd_ut_override: Some(2448000.0),
                ..CaseChartInput::default()
            },
        )
        .unwrap();
        c.id
    }

    fn decode(f: &ChartWheelFrame) -> image::RgbaImage {
        let bytes = crate::codec::decode_base64_standard(&f.png_base64).unwrap();
        image::load_from_memory(&bytes).unwrap().to_rgba8()
    }

    #[test]
    fn sky_wheel_decodes_at_requested_sizes_and_is_deterministic() {
        let tmp = Tmp::new("sky");
        for size in [150u32, 600, 1200] {
            let req = ChartWheelRequest { now_sky: true, jd_ut: Some(JD), size, ..Default::default() };
            let f = render_chart_wheel_in_root(&tmp.0, &req).unwrap();
            let img = decode(&f);
            assert_eq!((img.width(), img.height()), (size, size));
            assert!(f.summary.starts_with("Sky now at 12:00 UTC"), "{}", f.summary);
            assert!(f.summary.contains("Sun in Sagittarius"), "{}", f.summary);
            assert!(f.next_change_jd.unwrap() > JD);
            let again = render_chart_wheel_in_root(&tmp.0, &req).unwrap();
            assert_eq!(f.png_base64, again.png_base64);
        }
        // Corners stay transparent; theme drives the disc.
        let f = render_chart_wheel_in_root(&tmp.0, &ChartWheelRequest { now_sky: true, jd_ut: Some(JD), size: 200, theme: Some("cupertino_light".into()), ..Default::default() }).unwrap();
        let img = decode(&f);
        assert_eq!(img.get_pixel(0, 0).0[3], 0);
        assert_eq!(img.get_pixel(100, 100).0[3], 255);
    }

    #[test]
    fn bi_wheel_draws_outer_ring_and_summarises_transits() {
        let tmp = Tmp::new("bi");
        let case_id = with_case(&tmp);
        let base = ChartWheelRequest { case_id: Some(case_id), jd_ut: Some(JD), size: 600, transparent: true, ..Default::default() };
        let single = render_chart_wheel_in_root(&tmp.0, &base).unwrap();
        let bi = render_chart_wheel_in_root(&tmp.0, &ChartWheelRequest { transits: true, ..base.clone() }).unwrap();
        assert!(!single.is_bi_wheel && bi.is_bi_wheel);
        assert!(single.has_houses && single.next_change_jd.is_none());
        assert!(single.summary.starts_with("Natal chart of Ada: Sun in Aries"), "{}", single.summary);
        assert!(bi.summary.starts_with("Natal chart of Ada with transits for 12:00"), "{}", bi.summary);
        assert!(bi.summary.contains(" natal "), "{}", bi.summary);
        assert_eq!(bi.transit_planets.len(), 12);
        // Bi-wheel: zodiac band moves inward (solid at 0.78 r) and transit glyphs sit outside it.
        let ink = |img: &image::RgbaImage, frac: f32| {
            let (c, r) = (300.0f32, 297.0f32);
            (0..720)
                .filter(|k| {
                    let a = (*k as f32 * 0.5).to_radians();
                    img.get_pixel((c + r * frac * a.cos()) as u32, (c + r * frac * a.sin()) as u32).0[3] > 40
                })
                .count()
        };
        let (single_img, bi_img) = (decode(&single), decode(&bi));
        assert!(ink(&single_img, 0.78) < 400);
        assert!(ink(&bi_img, 0.78) > 700);
        let outer = ink(&bi_img, 0.925);
        assert!(outer > 10 && outer < 500, "transit ring ink {outer}");
        let es = render_chart_wheel_in_root(&tmp.0, &ChartWheelRequest { transits: true, lang: Some("es".into()), ..base }).unwrap();
        assert!(es.summary.starts_with("Carta natal de Ada con tránsitos"), "{}", es.summary);
    }

    #[test]
    fn timeline_chains_next_change_and_skip_png_returns_data() {
        let tmp = Tmp::new("tl");
        let req = ChartWheelRequest { now_sky: true, jd_ut: Some(JD), size: 300, skip_png: true, ..Default::default() };
        let frames = render_chart_wheel_timeline_in_root(&tmp.0, &req, None, Some(4), None).unwrap();
        assert_eq!(frames.len(), 4);
        for w in frames.windows(2) {
            assert_eq!(Some(w[1].generated_jd), w[0].next_change_jd);
        }
        assert!(frames[0].png_base64.is_empty() && !frames[0].planets.is_empty());
        let stepped = render_chart_wheel_timeline_in_root(&tmp.0, &req, None, Some(3), Some(30.0)).unwrap();
        assert!((stepped[2].generated_jd - JD - 1.0 / 24.0).abs() < 1e-9);
    }

    #[test]
    fn desktop_widget_configs_round_trip_and_sanitize() {
        let tmp = Tmp::new("desk");
        let w: DesktopChartWidget = serde_json::from_str(r#"{"title":"Ada","caseId":"c1","sizePx":5000,"opacity":0,"refresh":"bogus","anchor":"left"}"#).unwrap();
        let saved = save_desktop_chart_widget_in_root(&tmp.0, w).unwrap();
        assert!(saved.id.starts_with("desk_"));
        assert_eq!((saved.size_px, saved.opacity, saved.refresh.as_str(), saved.anchor.as_str()), (MAX_WHEEL_PX, 0.2, "live", "top_right"));
        assert!(saved.transits);
        let again = save_desktop_chart_widget_in_root(&tmp.0, DesktopChartWidget { size_px: 400, ..saved.clone() }).unwrap();
        let all = list_desktop_chart_widgets_in_root(&tmp.0);
        assert_eq!(all, vec![again]);
        assert!(delete_desktop_chart_widget_in_root(&tmp.0, &saved.id).unwrap());
        assert!(list_desktop_chart_widgets_in_root(&tmp.0).is_empty());
    }

    #[test]
    fn intent_json_shape_deserializes() {
        let cmd: crate::intent::Command = serde_json::from_str(
            r#"{"RenderChartWheelPng":{"case_id":"c1","transits":true,"size":320,"theme":"cupertino_dark"}}"#,
        )
        .unwrap();
        match cmd {
            crate::intent::Command::RenderChartWheelPng { request } => {
                assert_eq!(request.case_id.as_deref(), Some("c1"));
                assert!(request.transits && request.aspects && !request.now_sky);
                assert_eq!(request.size, 320);
            }
            other => panic!("unexpected {other:?}"),
        }
        let tl: crate::intent::Command =
            serde_json::from_str(r#"{"RenderChartWheelTimeline":{"now_sky":true,"count":3,"step_minutes":15}}"#).unwrap();
        assert!(matches!(tl, crate::intent::Command::RenderChartWheelTimeline { count: Some(3), .. }));
    }

    #[test]
    fn perf_600px_frame() {
        let tmp = Tmp::new("perf");
        let case_id = with_case(&tmp);
        let req = ChartWheelRequest { case_id: Some(case_id), transits: true, jd_ut: Some(JD), size: 600, ..Default::default() };
        let _ = render_chart_wheel_in_root(&tmp.0, &req).unwrap();
        let time = |r: &ChartWheelRequest| {
            let t = std::time::Instant::now();
            for _ in 0..5 {
                render_chart_wheel_in_root(&tmp.0, r).unwrap();
            }
            t.elapsed().as_secs_f64() * 1000.0 / 5.0
        };
        // PARABOLA_WHEEL_DUMP=<dir> writes sample frames for eyeballing.
        if let Ok(dir) = std::env::var("PARABOLA_WHEEL_DUMP") {
            for (name, r) in [
                ("bi_600", req.clone()),
                ("natal_600_light", ChartWheelRequest { transits: false, theme: Some("cupertino_light".into()), ..req.clone() }),
                ("sky_150", ChartWheelRequest { now_sky: true, size: 150, ..req.clone() }),
                ("bi_1200", ChartWheelRequest { size: 1200, ..req.clone() }),
            ] {
                let f = render_chart_wheel_in_root(&tmp.0, &r).unwrap();
                let bytes = crate::codec::decode_base64_standard(&f.png_base64).unwrap();
                std::fs::write(format!("{dir}/{name}.png"), bytes).unwrap();
            }
        }
        let full = time(&req);
        let data = time(&ChartWheelRequest { skip_png: true, ..req.clone() });
        eprintln!("chart wheel 600px bi-wheel: {full:.1} ms/frame ({data:.1} ms positions, {:.1} ms raster+PNG)", full - data);
    }
}
