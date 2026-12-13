//! Lean Zero-Font-Dependency Astrological Sticker, Rich Message & HD Cast Stage Renderer.
//!
//! Renders transparent `512x512` die-cut astrological stickers, iMessage / Google Messages
//! rich deep-link bundles + screen-reader `altText`, full sticker packs (`manifest.json`),
//! and `1280x720` widescreen stage frames for Chromecast Castv2 media casting.

use std::collections::BTreeMap;
use std::fs;
use std::io::Cursor;
use std::path::PathBuf;

use image::{ImageFormat, Rgba, RgbaImage};
use laminar_one::sidereal::SiderealConfig;
use serde::{Deserialize, Serialize};

use crate::analysis::{FullChartAnalysis, compute_full_chart_analysis_with_sidereal};
use crate::cast::CastStageState;
use crate::codec::encode_base64_standard;
use crate::patterns::{current_utc_jd, format_deep_time_jd};

const DEFAULT_STICKER_DIM: u32 = 512;
const MIN_DIM: u32 = 64;
const MAX_DIM: u32 = 1920;

fn sign_abbr(sign_index: u8) -> &'static str {
    crate::zodiac::SIGN_ABBR[sign_index as usize % 12]
}

fn sign_full_name(sign_index: u8) -> &'static str {
    crate::zodiac::sign_name(sign_index as usize)
}

fn default_now_jd() -> f64 {
    current_utc_jd()
}

fn default_true() -> bool {
    true
}

fn default_lat() -> f64 {
    51.4779
}

fn default_lon() -> f64 {
    -0.0015
}

fn default_hsys() -> String {
    "W".to_string()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StickerTemplateInfo {
    pub id: String,
    pub title: String,
    pub description: String,
    pub recommended_width: u32,
    pub recommended_height: u32,
    pub supports_die_cut: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RenderStickerRequest {
    #[serde(default = "default_template_id")]
    pub template: String,
    #[serde(default = "default_now_jd", alias = "jd_ut")]
    pub jd_ut: f64,
    #[serde(default = "default_true", alias = "has_location")]
    pub has_location: bool,
    #[serde(default = "default_lat")]
    pub lat: f64,
    #[serde(default = "default_lon")]
    pub lon: f64,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default, alias = "sidereal_ayanamsa")]
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, alias = "sidereal_config")]
    pub sidereal_config: Option<SiderealConfig>,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub subtitle: Option<String>,
    #[serde(default, alias = "secondary_jd_ut")]
    pub secondary_jd_ut: Option<f64>,
    #[serde(default = "default_true", alias = "transparent_die_cut")]
    pub transparent_die_cut: bool,
    #[serde(default, alias = "output_path")]
    pub output_path: Option<String>,
    #[serde(default)]
    pub width: Option<u32>,
    #[serde(default)]
    pub height: Option<u32>,
    /// Sticker Studio overrides for social stickers (and the `custom` template).
    #[serde(default)]
    pub banner: Option<String>,
    #[serde(default)]
    pub tagline: Option<String>,
    #[serde(default, alias = "accent_argb")]
    pub accent_argb: Option<u32>,
    /// One of [`STICKER_ICON_IDS`].
    #[serde(default)]
    pub icon: Option<String>,
}

fn default_template_id() -> String {
    "natal_wheel".to_string()
}

impl Default for RenderStickerRequest {
    fn default() -> Self {
        Self {
            template: default_template_id(),
            jd_ut: current_utc_jd(),
            has_location: true,
            lat: 51.4779,
            lon: -0.0015,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            title: None,
            subtitle: None,
            secondary_jd_ut: None,
            transparent_die_cut: true,
            output_path: None,
            width: None,
            height: None,
            banner: None,
            tagline: None,
            accent_argb: None,
            icon: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RichAstroMessagePayload {
    pub template: String,
    pub title: String,
    pub subtitle: String,
    pub alt_text: String,
    pub deep_link_uri: String,
    pub imessage_query_items: BTreeMap<String, String>,
    pub android_share_extras: BTreeMap<String, String>,
    pub width: u32,
    pub height: u32,
    pub transparent_die_cut: bool,
    pub png_base64: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub output_path: Option<String>,
    pub blake3_hex: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StickerPackItem {
    pub template: String,
    pub title: String,
    pub file_name: String,
    pub file_path: String,
    pub alt_text: String,
    pub deep_link_uri: String,
    pub width: u32,
    pub height: u32,
    pub blake3_hex: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StickerPackManifest {
    pub pack_id: String,
    pub title: String,
    pub output_dir: String,
    pub tray_icon_path: String,
    pub manifest_path: String,
    pub items: Vec<StickerPackItem>,
}

pub fn list_sticker_templates() -> Vec<StickerTemplateInfo> {
    vec![
        StickerTemplateInfo {
            id: "natal_wheel".to_string(),
            title: "Natal Wheel Die-Cut".to_string(),
            description:
                "High-contrast nocturnal zodiac wheel sticker with live planets, aspects & angles"
                    .to_string(),
            recommended_width: DEFAULT_STICKER_DIM,
            recommended_height: DEFAULT_STICKER_DIM,
            supports_die_cut: true,
        },
        StickerTemplateInfo {
            id: "big_three_badge".to_string(),
            title: "Big Three Crest".to_string(),
            description:
                "Sun, Moon & Rising sign badge sticker with vector glyphs and deep-link card"
                    .to_string(),
            recommended_width: DEFAULT_STICKER_DIM,
            recommended_height: DEFAULT_STICKER_DIM,
            supports_die_cut: true,
        },
        StickerTemplateInfo {
            id: "moon_phase".to_string(),
            title: "Lunar Phase Orb".to_string(),
            description:
                "Lit lunar terminator disc with live Moon illumination percentage and sign"
                    .to_string(),
            recommended_width: DEFAULT_STICKER_DIM,
            recommended_height: DEFAULT_STICKER_DIM,
            supports_die_cut: true,
        },
        StickerTemplateInfo {
            id: "transit_alert".to_string(),
            title: "Transit Alert Seal".to_string(),
            description: "Tight transit or Saturn Return emblem highlighting exact planetary orbs"
                .to_string(),
            recommended_width: DEFAULT_STICKER_DIM,
            recommended_height: DEFAULT_STICKER_DIM,
            supports_die_cut: true,
        },
        StickerTemplateInfo {
            id: "synastry_spark".to_string(),
            title: "Synastry Spark Biwheel".to_string(),
            description:
                "Dual-ring Saturn/Jupiter/Venus harmonic comparison crest with cross-aspect chords"
                    .to_string(),
            recommended_width: DEFAULT_STICKER_DIM,
            recommended_height: DEFAULT_STICKER_DIM,
            supports_die_cut: true,
        },
    ]
    .into_iter()
    .chain(SOCIAL_STICKERS.iter().map(|s| StickerTemplateInfo {
        id: s.id.to_string(),
        title: s.chip_title.to_string(),
        description: format!("{}: {}", s.banner, s.art_alt),
        recommended_width: DEFAULT_STICKER_DIM,
        recommended_height: DEFAULT_STICKER_DIM,
        supports_die_cut: true,
    }))
    .collect()
}

// ─── Minimal Anti-Aliased Vector Canvas & Stroke Font ─────────────────────────

#[derive(Clone, Copy)]
pub struct Color4 {
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub a: u8,
}

impl Color4 {
    pub const fn rgba(r: u8, g: u8, b: u8, a: u8) -> Self {
        Self { r, g, b, a }
    }
    pub const fn rgb(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b, a: 255 }
    }
    pub fn with_alpha(self, alpha: f32) -> Self {
        Self {
            r: self.r,
            g: self.g,
            b: self.b,
            a: ((self.a as f32) * alpha.clamp(0.0, 1.0)).round() as u8,
        }
    }
}

#[inline]
pub(crate) fn blend_px(img: &mut RgbaImage, x: i32, y: i32, c: Color4, cov: f32) {
    if x < 0 || y < 0 || x >= img.width() as i32 || y >= img.height() as i32 {
        return;
    }
    let sa = ((c.a as f32) / 255.0) * cov.clamp(0.0, 1.0);
    if sa <= 0.002 {
        return;
    }
    let px = img.get_pixel_mut(x as u32, y as u32);
    let da = (px.0[3] as f32) / 255.0;
    let out_a = sa + da * (1.0 - sa);
    if out_a <= 1e-4 {
        *px = Rgba([0, 0, 0, 0]);
        return;
    }
    let r = (c.r as f32 * sa + px.0[0] as f32 * da * (1.0 - sa)) / out_a;
    let g = (c.g as f32 * sa + px.0[1] as f32 * da * (1.0 - sa)) / out_a;
    let b = (c.b as f32 * sa + px.0[2] as f32 * da * (1.0 - sa)) / out_a;
    px.0[0] = r.round().clamp(0.0, 255.0) as u8;
    px.0[1] = g.round().clamp(0.0, 255.0) as u8;
    px.0[2] = b.round().clamp(0.0, 255.0) as u8;
    px.0[3] = (out_a * 255.0).round().clamp(0.0, 255.0) as u8;
}

fn rasterize_sdf_aa(
    img: &mut RgbaImage,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    pad: f32,
    c: Color4,
    sdf_fn: impl Fn(f32, f32) -> f32,
) {
    let min_x = (x0 - pad - 1.5).floor().max(0.0) as i32;
    let min_y = (y0 - pad - 1.5).floor().max(0.0) as i32;
    let max_x = (x1 + pad + 1.5).ceil().min(img.width() as f32 - 1.0) as i32;
    let max_y = (y1 + pad + 1.5).ceil().min(img.height() as f32 - 1.0) as i32;
    for py in min_y..=max_y {
        let fy = py as f32 + 0.5;
        for px in min_x..=max_x {
            let fx = px as f32 + 0.5;
            let cov = (0.75 - sdf_fn(fx, fy)).clamp(0.0, 1.0);
            if cov > 0.0 {
                blend_px(img, px, py, c, cov);
            }
        }
    }
}

#[inline]
fn rounded_rect_sdf(fx: f32, fy: f32, cx: f32, cy: f32, hx: f32, hy: f32, r: f32) -> f32 {
    let dx = (fx - cx).abs() - hx;
    let dy = (fy - cy).abs() - hy;
    dx.max(0.0).hypot(dy.max(0.0)) + dx.max(dy).min(0.0) - r
}

pub fn fill_circle_aa(img: &mut RgbaImage, cx: f32, cy: f32, r: f32, c: Color4) {
    rasterize_sdf_aa(img, cx - r, cy - r, cx + r, cy + r, 0.0, c, |fx, fy| {
        (fx - cx).hypot(fy - cy) - r
    });
}

pub fn stroke_circle_aa(img: &mut RgbaImage, cx: f32, cy: f32, r: f32, width: f32, c: Color4) {
    let half = (width * 0.5).max(0.45);
    rasterize_sdf_aa(img, cx - r, cy - r, cx + r, cy + r, half, c, |fx, fy| {
        ((fx - cx).hypot(fy - cy) - r).abs() - half
    });
}

#[inline]
fn dist_point_to_seg(px: f32, py: f32, ax: f32, ay: f32, bx: f32, by: f32) -> f32 {
    let vx = bx - ax;
    let vy = by - ay;
    let len2 = vx * vx + vy * vy;
    if len2 <= 1e-6 {
        return (px - ax).hypot(py - ay);
    }
    let t = (((px - ax) * vx + (py - ay) * vy) / len2).clamp(0.0, 1.0);
    let qx = ax + vx * t;
    let qy = ay + vy * t;
    (px - qx).hypot(py - qy)
}

pub fn draw_line_aa(
    img: &mut RgbaImage,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    thickness: f32,
    c: Color4,
) {
    let half = (thickness * 0.5).max(0.45);
    rasterize_sdf_aa(
        img,
        x0.min(x1),
        y0.min(y1),
        x0.max(x1),
        y0.max(y1),
        half,
        c,
        |fx, fy| dist_point_to_seg(fx, fy, x0, y0, x1, y1) - half,
    );
}

pub fn draw_arc_aa(
    img: &mut RgbaImage,
    cx: f32,
    cy: f32,
    r: f32,
    start_deg: f32,
    end_deg: f32,
    thickness: f32,
    c: Color4,
) {
    let span = (end_deg - start_deg).abs();
    let segs = ((span * r.to_radians()) / 3.0).ceil().clamp(6.0, 72.0) as usize;
    for i in 0..segs {
        let t0 = i as f32 / segs as f32;
        let t1 = (i + 1) as f32 / segs as f32;
        let a0 = (start_deg + (end_deg - start_deg) * t0).to_radians();
        let a1 = (start_deg + (end_deg - start_deg) * t1).to_radians();
        draw_line_aa(
            img,
            cx + r * a0.cos(),
            cy + r * a0.sin(),
            cx + r * a1.cos(),
            cy + r * a1.sin(),
            thickness,
            c,
        );
    }
}

pub fn fill_rounded_rect_aa(
    img: &mut RgbaImage,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    c: Color4,
) {
    let r = radius.min(w * 0.5).min(h * 0.5);
    let (hx, hy, cx, cy) = (w * 0.5 - r, h * 0.5 - r, x + w * 0.5, y + h * 0.5);
    rasterize_sdf_aa(img, x, y, x + w, y + h, 0.0, c, |fx, fy| {
        rounded_rect_sdf(fx, fy, cx, cy, hx, hy, r)
    });
}

pub fn stroke_rounded_rect_aa(
    img: &mut RgbaImage,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    thickness: f32,
    c: Color4,
) {
    let r = radius.min(w * 0.5).min(h * 0.5);
    let half = (thickness * 0.5).max(0.45);
    let (hx, hy, cx, cy) = (w * 0.5 - r, h * 0.5 - r, x + w * 0.5, y + h * 0.5);
    rasterize_sdf_aa(img, x, y, x + w, y + h, half, c, |fx, fy| {
        rounded_rect_sdf(fx, fy, cx, cy, hx, hy, r).abs() - half
    });
}

/// Applies a crisp peel-off white die-cut contour behind any non-transparent artwork.
fn apply_die_cut_halo(src: &RgbaImage, halo_radius: i32, border_color: Color4) -> RgbaImage {
    let w = src.width() as i32;
    let h = src.height() as i32;
    let mut out = RgbaImage::from_pixel(w as u32, h as u32, Rgba([0, 0, 0, 0]));
    let r2 = (halo_radius as f32 + 0.5) * (halo_radius as f32 + 0.5);

    for y in 0..h {
        for x in 0..w {
            let mut max_a: f32 = 0.0;
            let sy0 = (y - halo_radius).max(0);
            let sy1 = (y + halo_radius).min(h - 1);
            let sx0 = (x - halo_radius).max(0);
            let sx1 = (x + halo_radius).min(w - 1);
            for sy in sy0..=sy1 {
                let dy = (sy - y) as f32;
                for sx in sx0..=sx1 {
                    let dx = (sx - x) as f32;
                    let d2 = dx * dx + dy * dy;
                    if d2 <= r2 {
                        let a = src.get_pixel(sx as u32, sy as u32).0[3] as f32 / 255.0;
                        if a > max_a {
                            max_a = a;
                        }
                    }
                }
            }
            if max_a > 0.02 {
                blend_px(&mut out, x, y, border_color, max_a);
            }
        }
    }

    // Composite foreground over halo
    for y in 0..h as u32 {
        for x in 0..w as u32 {
            let p = src.get_pixel(x, y).0;
            if p[3] > 0 {
                blend_px(
                    &mut out,
                    x as i32,
                    y as i32,
                    Color4::rgba(p[0], p[1], p[2], p[3]),
                    1.0,
                );
            }
        }
    }
    out
}

/// Built-in 4x6 vector segment glyphs (zero external TTF/bitmap dependencies).
fn vector_char_segments(ch: char) -> &'static [(f32, f32, f32, f32)] {
    match ch.to_ascii_uppercase() {
        'A' => &[
            (0.0, 1.0, 0.5, 0.0),
            (0.5, 0.0, 1.0, 1.0),
            (0.2, 0.65, 0.8, 0.65),
        ],
        'B' => &[
            (0.0, 0.0, 0.0, 1.0),
            (0.0, 0.0, 0.75, 0.0),
            (0.75, 0.0, 0.95, 0.25),
            (0.95, 0.25, 0.75, 0.48),
            (0.0, 0.48, 0.78, 0.48),
            (0.78, 0.48, 1.0, 0.74),
            (1.0, 0.74, 0.78, 1.0),
            (0.78, 1.0, 0.0, 1.0),
        ],
        'C' => &[
            (1.0, 0.2, 0.75, 0.0),
            (0.75, 0.0, 0.25, 0.0),
            (0.25, 0.0, 0.0, 0.25),
            (0.0, 0.25, 0.0, 0.75),
            (0.0, 0.75, 0.25, 1.0),
            (0.25, 1.0, 0.75, 1.0),
            (0.75, 1.0, 1.0, 0.8),
        ],
        'D' => &[
            (0.0, 0.0, 0.0, 1.0),
            (0.0, 0.0, 0.7, 0.0),
            (0.7, 0.0, 1.0, 0.3),
            (1.0, 0.3, 1.0, 0.7),
            (1.0, 0.7, 0.7, 1.0),
            (0.7, 1.0, 0.0, 1.0),
        ],
        'E' => &[
            (0.95, 0.0, 0.0, 0.0),
            (0.0, 0.0, 0.0, 1.0),
            (0.0, 1.0, 0.95, 1.0),
            (0.0, 0.5, 0.75, 0.5),
        ],
        'F' => &[
            (0.95, 0.0, 0.0, 0.0),
            (0.0, 0.0, 0.0, 1.0),
            (0.0, 0.5, 0.75, 0.5),
        ],
        'G' => &[
            (0.95, 0.18, 0.7, 0.0),
            (0.7, 0.0, 0.25, 0.0),
            (0.25, 0.0, 0.0, 0.25),
            (0.0, 0.25, 0.0, 0.75),
            (0.0, 0.75, 0.25, 1.0),
            (0.25, 1.0, 0.85, 1.0),
            (0.85, 1.0, 0.95, 0.55),
            (0.95, 0.55, 0.5, 0.55),
        ],
        'H' => &[
            (0.0, 0.0, 0.0, 1.0),
            (1.0, 0.0, 1.0, 1.0),
            (0.0, 0.5, 1.0, 0.5),
        ],
        'I' => &[
            (0.2, 0.0, 0.8, 0.0),
            (0.5, 0.0, 0.5, 1.0),
            (0.2, 1.0, 0.8, 1.0),
        ],
        'J' => &[
            (0.85, 0.0, 0.85, 0.75),
            (0.85, 0.75, 0.55, 1.0),
            (0.55, 1.0, 0.2, 1.0),
            (0.2, 1.0, 0.0, 0.75),
        ],
        'K' => &[
            (0.0, 0.0, 0.0, 1.0),
            (0.95, 0.0, 0.05, 0.55),
            (0.25, 0.44, 0.98, 1.0),
        ],
        'L' => &[(0.05, 0.0, 0.05, 1.0), (0.05, 1.0, 0.95, 1.0)],
        'M' => &[
            (0.0, 1.0, 0.0, 0.0),
            (0.0, 0.0, 0.5, 0.55),
            (0.5, 0.55, 1.0, 0.0),
            (1.0, 0.0, 1.0, 1.0),
        ],
        'N' => &[
            (0.0, 1.0, 0.0, 0.0),
            (0.0, 0.0, 1.0, 1.0),
            (1.0, 1.0, 1.0, 0.0),
        ],
        'O' | '0' => &[
            (0.3, 0.0, 0.7, 0.0),
            (0.7, 0.0, 1.0, 0.25),
            (1.0, 0.25, 1.0, 0.75),
            (1.0, 0.75, 0.7, 1.0),
            (0.7, 1.0, 0.3, 1.0),
            (0.3, 1.0, 0.0, 0.75),
            (0.0, 0.75, 0.0, 0.25),
            (0.0, 0.25, 0.3, 0.0),
        ],
        'P' => &[
            (0.0, 1.0, 0.0, 0.0),
            (0.0, 0.0, 0.75, 0.0),
            (0.75, 0.0, 1.0, 0.25),
            (1.0, 0.25, 0.75, 0.52),
            (0.75, 0.52, 0.0, 0.52),
        ],
        'Q' => &[
            (0.3, 0.0, 0.7, 0.0),
            (0.7, 0.0, 1.0, 0.25),
            (1.0, 0.25, 1.0, 0.75),
            (1.0, 0.75, 0.7, 1.0),
            (0.7, 1.0, 0.3, 1.0),
            (0.3, 1.0, 0.0, 0.75),
            (0.0, 0.75, 0.0, 0.25),
            (0.0, 0.25, 0.3, 0.0),
            (0.55, 0.68, 1.05, 1.05),
        ],
        'R' => &[
            (0.0, 1.0, 0.0, 0.0),
            (0.0, 0.0, 0.75, 0.0),
            (0.75, 0.0, 1.0, 0.25),
            (1.0, 0.25, 0.75, 0.52),
            (0.75, 0.52, 0.0, 0.52),
            (0.55, 0.52, 1.0, 1.0),
        ],
        'S' => &[
            (0.95, 0.15, 0.72, 0.0),
            (0.72, 0.0, 0.25, 0.0),
            (0.25, 0.0, 0.0, 0.2),
            (0.0, 0.2, 0.2, 0.45),
            (0.2, 0.45, 0.8, 0.55),
            (0.8, 0.55, 1.0, 0.78),
            (1.0, 0.78, 0.75, 1.0),
            (0.75, 1.0, 0.22, 1.0),
            (0.22, 1.0, 0.0, 0.85),
        ],
        'T' => &[(0.0, 0.0, 1.0, 0.0), (0.5, 0.0, 0.5, 1.0)],
        'U' => &[
            (0.0, 0.0, 0.0, 0.75),
            (0.0, 0.75, 0.28, 1.0),
            (0.28, 1.0, 0.72, 1.0),
            (0.72, 1.0, 1.0, 0.75),
            (1.0, 0.75, 1.0, 0.0),
        ],
        'V' => &[(0.0, 0.0, 0.5, 1.0), (0.5, 1.0, 1.0, 0.0)],
        'W' => &[
            (0.0, 0.0, 0.25, 1.0),
            (0.25, 1.0, 0.5, 0.45),
            (0.5, 0.45, 0.75, 1.0),
            (0.75, 1.0, 1.0, 0.0),
        ],
        'X' => &[(0.0, 0.0, 1.0, 1.0), (1.0, 0.0, 0.0, 1.0)],
        'Y' => &[
            (0.0, 0.0, 0.5, 0.52),
            (1.0, 0.0, 0.5, 0.52),
            (0.5, 0.52, 0.5, 1.0),
        ],
        'Z' => &[
            (0.0, 0.0, 1.0, 0.0),
            (1.0, 0.0, 0.0, 1.0),
            (0.0, 1.0, 1.0, 1.0),
        ],
        '1' => &[
            (0.25, 0.2, 0.55, 0.0),
            (0.55, 0.0, 0.55, 1.0),
            (0.2, 1.0, 0.9, 1.0),
        ],
        '2' => &[
            (0.05, 0.22, 0.3, 0.0),
            (0.3, 0.0, 0.75, 0.0),
            (0.75, 0.0, 0.98, 0.24),
            (0.98, 0.24, 0.02, 1.0),
            (0.02, 1.0, 0.98, 1.0),
        ],
        '3' => &[
            (0.08, 0.15, 0.3, 0.0),
            (0.3, 0.0, 0.75, 0.0),
            (0.75, 0.0, 0.98, 0.22),
            (0.98, 0.22, 0.72, 0.48),
            (0.38, 0.48, 0.72, 0.48),
            (0.72, 0.48, 1.0, 0.75),
            (1.0, 0.75, 0.75, 1.0),
            (0.75, 1.0, 0.28, 1.0),
            (0.28, 1.0, 0.05, 0.85),
        ],
        '4' => &[
            (0.75, 1.0, 0.75, 0.0),
            (0.75, 0.0, 0.02, 0.68),
            (0.02, 0.68, 0.98, 0.68),
        ],
        '5' => &[
            (0.95, 0.0, 0.1, 0.0),
            (0.1, 0.0, 0.05, 0.45),
            (0.05, 0.45, 0.75, 0.45),
            (0.75, 0.45, 0.98, 0.68),
            (0.98, 0.68, 0.75, 1.0),
            (0.75, 1.0, 0.08, 1.0),
        ],
        '6' => &[
            (0.85, 0.05, 0.35, 0.0),
            (0.35, 0.0, 0.0, 0.35),
            (0.0, 0.35, 0.0, 0.78),
            (0.0, 0.78, 0.25, 1.0),
            (0.25, 1.0, 0.78, 1.0),
            (0.78, 1.0, 0.98, 0.76),
            (0.98, 0.76, 0.78, 0.5),
            (0.78, 0.5, 0.0, 0.5),
        ],
        '7' => &[(0.05, 0.0, 0.98, 0.0), (0.98, 0.0, 0.32, 1.0)],
        '8' => &[
            (0.25, 0.0, 0.75, 0.0),
            (0.75, 0.0, 0.95, 0.22),
            (0.95, 0.22, 0.75, 0.48),
            (0.75, 0.48, 0.25, 0.48),
            (0.25, 0.48, 0.05, 0.22),
            (0.05, 0.22, 0.25, 0.0),
            (0.25, 0.48, 0.0, 0.76),
            (0.0, 0.76, 0.25, 1.0),
            (0.25, 1.0, 0.75, 1.0),
            (0.75, 1.0, 1.0, 0.76),
            (1.0, 0.76, 0.75, 0.48),
        ],
        '9' => &[
            (0.15, 0.95, 0.7, 1.0),
            (0.7, 1.0, 1.0, 0.65),
            (1.0, 0.65, 1.0, 0.2),
            (1.0, 0.2, 0.75, 0.0),
            (0.75, 0.0, 0.25, 0.0),
            (0.25, 0.0, 0.02, 0.24),
            (0.02, 0.24, 0.25, 0.5),
            (0.25, 0.5, 1.0, 0.5),
        ],
        '-' => &[(0.15, 0.5, 0.85, 0.5)],
        '+' => &[(0.15, 0.5, 0.85, 0.5), (0.5, 0.18, 0.5, 0.82)],
        '/' => &[(0.85, 0.05, 0.15, 0.95)],
        ':' => &[(0.45, 0.25, 0.55, 0.25), (0.45, 0.75, 0.55, 0.75)],
        '.' => &[(0.42, 0.88, 0.58, 0.98)],
        ',' => &[(0.52, 0.85, 0.35, 1.08)],
        '%' => &[
            (0.1, 0.1, 0.32, 0.1),
            (0.32, 0.1, 0.32, 0.3),
            (0.32, 0.3, 0.1, 0.3),
            (0.1, 0.3, 0.1, 0.1),
            (0.9, 0.05, 0.1, 0.95),
            (0.68, 0.7, 0.9, 0.7),
            (0.9, 0.7, 0.9, 0.9),
            (0.9, 0.9, 0.68, 0.9),
            (0.68, 0.9, 0.68, 0.7),
        ],
        '°' => &[
            (0.3, 0.05, 0.65, 0.05),
            (0.65, 0.05, 0.65, 0.35),
            (0.65, 0.35, 0.3, 0.35),
            (0.3, 0.35, 0.3, 0.05),
        ],
        '\'' => &[(0.48, 0.05, 0.42, 0.32)],
        '•' => &[
            (0.35, 0.42, 0.65, 0.42),
            (0.65, 0.42, 0.65, 0.58),
            (0.65, 0.58, 0.35, 0.58),
            (0.35, 0.58, 0.35, 0.42),
        ],
        '|' => &[(0.5, 0.05, 0.5, 0.95)],
        '!' => &[(0.5, 0.0, 0.5, 0.66), (0.5, 0.9, 0.5, 0.98)],
        '?' => &[
            (0.08, 0.18, 0.3, 0.0),
            (0.3, 0.0, 0.75, 0.0),
            (0.75, 0.0, 0.95, 0.2),
            (0.95, 0.2, 0.5, 0.5),
            (0.5, 0.5, 0.5, 0.68),
            (0.5, 0.9, 0.5, 0.98),
        ],
        _ => &[],
    }
}

pub fn draw_text_aa(
    img: &mut RgbaImage,
    text: &str,
    x: f32,
    y: f32,
    char_h: f32,
    c: Color4,
    centered: bool,
) {
    let char_w = char_h * 0.56;
    let step = char_w * 1.32;
    let count = text.chars().count();
    if count == 0 {
        return;
    }
    let total_w = (count as f32 - 1.0) * step + char_w;
    let mut cur_x = if centered { x - total_w * 0.5 } else { x };
    let stroke = (char_h * 0.115).max(1.25);

    for ch in text.chars() {
        for &(x0, y0, x1, y1) in vector_char_segments(ch) {
            draw_line_aa(
                img,
                cur_x + x0 * char_w,
                y + y0 * char_h,
                cur_x + x1 * char_w,
                y + y1 * char_h,
                stroke,
                c,
            );
        }
        cur_x += step;
    }
}

/// Crisp vector astrological body glyphs centered at `(cx, cy)` with radius `r`.
pub fn draw_planet_glyph_aa(
    img: &mut RgbaImage,
    body_id: i32,
    cx: f32,
    cy: f32,
    r: f32,
    c: Color4,
) {
    let w = (r * 0.18).max(1.3);
    match body_id {
        0 => {
            // Sun
            stroke_circle_aa(img, cx, cy, r * 0.78, w, c);
            fill_circle_aa(img, cx, cy, r * 0.18, c);
        }
        1 => {
            // Moon crescent
            draw_arc_aa(img, cx + r * 0.12, cy, r * 0.72, -110.0, 110.0, w, c);
            draw_arc_aa(img, cx + r * 0.45, cy, r * 0.56, -98.0, 98.0, w, c);
        }
        2 => {
            // Mercury
            stroke_circle_aa(img, cx, cy - r * 0.1, r * 0.38, w, c);
            draw_arc_aa(img, cx, cy - r * 0.72, r * 0.42, 20.0, 160.0, w, c);
            draw_line_aa(img, cx, cy + r * 0.28, cx, cy + r * 0.85, w, c);
            draw_line_aa(
                img,
                cx - r * 0.35,
                cy + r * 0.58,
                cx + r * 0.35,
                cy + r * 0.58,
                w,
                c,
            );
        }
        3 => {
            // Venus
            stroke_circle_aa(img, cx, cy - r * 0.25, r * 0.44, w, c);
            draw_line_aa(img, cx, cy + r * 0.19, cx, cy + r * 0.86, w, c);
            draw_line_aa(
                img,
                cx - r * 0.35,
                cy + r * 0.56,
                cx + r * 0.35,
                cy + r * 0.56,
                w,
                c,
            );
        }
        4 => {
            // Mars
            stroke_circle_aa(img, cx - r * 0.14, cy + r * 0.14, r * 0.44, w, c);
            draw_line_aa(
                img,
                cx + r * 0.18,
                cy - r * 0.18,
                cx + r * 0.72,
                cy - r * 0.72,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx + r * 0.32,
                cy - r * 0.72,
                cx + r * 0.72,
                cy - r * 0.72,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx + r * 0.72,
                cy - r * 0.72,
                cx + r * 0.72,
                cy - r * 0.32,
                w,
                c,
            );
        }
        5 => {
            // Jupiter
            draw_arc_aa(
                img,
                cx - r * 0.25,
                cy - r * 0.28,
                r * 0.35,
                -140.0,
                70.0,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx - r * 0.45,
                cy + r * 0.28,
                cx + r * 0.65,
                cy + r * 0.28,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx + r * 0.28,
                cy - r * 0.65,
                cx + r * 0.28,
                cy + r * 0.75,
                w,
                c,
            );
        }
        6 => {
            // Saturn
            draw_line_aa(
                img,
                cx - r * 0.45,
                cy - r * 0.52,
                cx + r * 0.15,
                cy - r * 0.52,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx - r * 0.18,
                cy - r * 0.78,
                cx - r * 0.18,
                cy + r * 0.58,
                w,
                c,
            );
            draw_arc_aa(
                img,
                cx + r * 0.18,
                cy + r * 0.16,
                r * 0.4,
                -145.0,
                75.0,
                w,
                c,
            );
        }
        7 => {
            // Uranus
            stroke_circle_aa(img, cx, cy + r * 0.42, r * 0.28, w, c);
            draw_line_aa(img, cx, cy - r * 0.55, cx, cy + r * 0.14, w, c);
            draw_line_aa(
                img,
                cx - r * 0.48,
                cy - r * 0.55,
                cx - r * 0.48,
                cy + r * 0.18,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx + r * 0.48,
                cy - r * 0.55,
                cx + r * 0.48,
                cy + r * 0.18,
                w,
                c,
            );
            draw_line_aa(
                img,
                cx - r * 0.48,
                cy - r * 0.18,
                cx + r * 0.48,
                cy - r * 0.18,
                w,
                c,
            );
        }
        8 => {
            // Neptune
            draw_line_aa(img, cx, cy - r * 0.72, cx, cy + r * 0.78, w, c);
            draw_arc_aa(img, cx, cy - r * 0.28, r * 0.54, 15.0, 165.0, w, c);
            draw_line_aa(
                img,
                cx - r * 0.35,
                cy + r * 0.46,
                cx + r * 0.35,
                cy + r * 0.46,
                w,
                c,
            );
        }
        9 => {
            // Pluto (orb over chalice)
            stroke_circle_aa(img, cx, cy - r * 0.42, r * 0.26, w, c);
            draw_arc_aa(img, cx, cy - r * 0.42, r * 0.55, 10.0, 170.0, w, c);
            draw_line_aa(img, cx, cy + r * 0.13, cx, cy + r * 0.8, w, c);
            draw_line_aa(
                img,
                cx - r * 0.36,
                cy + r * 0.5,
                cx + r * 0.36,
                cy + r * 0.5,
                w,
                c,
            );
        }
        15 => {
            // Chiron key
            stroke_circle_aa(img, cx, cy + r * 0.42, r * 0.3, w, c);
            draw_line_aa(img, cx, cy - r * 0.75, cx, cy + r * 0.12, w, c);
            draw_line_aa(img, cx + r * 0.46, cy - r * 0.65, cx, cy - r * 0.22, w, c);
            draw_line_aa(img, cx, cy - r * 0.22, cx + r * 0.46, cy + r * 0.16, w, c);
        }
        _ => {
            fill_circle_aa(img, cx, cy, r * 0.38, c);
        }
    }
}

fn draw_natal_wheel_artwork(
    img: &mut RgbaImage,
    analysis: &FullChartAnalysis,
    secondary: Option<&FullChartAnalysis>,
    has_location: bool,
    title: &str,
    subtitle: &str,
) {
    let w = img.width() as f32;
    let h = img.height() as f32;
    let cx = w * 0.5;
    let cy = h * 0.5 - h * 0.03;
    let outer_r = w.min(h) * 0.40;
    let inner_z = outer_r * 0.80;
    let inner_h = outer_r * 0.65;
    let planet_r = outer_r * 0.50;

    let bg = Color4::rgb(14, 17, 27);
    let surface = Color4::rgb(22, 27, 43);
    let accent = Color4::rgb(0, 240, 255);
    let primary = Color4::rgb(138, 114, 255);
    let gold = Color4::rgb(245, 200, 91);
    let text = Color4::rgb(240, 245, 252);
    let muted = Color4::rgb(156, 169, 195);

    // Outer circular medallion badge
    fill_circle_aa(img, cx, cy, outer_r + 14.0, bg);
    fill_circle_aa(img, cx, cy, inner_h, surface);
    stroke_circle_aa(img, cx, cy, outer_r, 2.0, primary);
    stroke_circle_aa(img, cx, cy, inner_z, 1.6, primary.with_alpha(0.7));
    stroke_circle_aa(img, cx, cy, inner_h, 1.2, accent.with_alpha(0.35));

    let anchor_lon = if has_location && analysis.cusps.len() >= 13 {
        analysis.asc
    } else {
        0.0
    };
    let to_rad =
        |lon: f64| -> f32 { ((180.0 + anchor_lon - lon).rem_euclid(360.0) as f32).to_radians() };

    // Zodiac spokes
    for i in 0..12 {
        let a = to_rad(i as f64 * 30.0);
        draw_line_aa(
            img,
            cx + inner_z * a.cos(),
            cy + inner_z * a.sin(),
            cx + outer_r * a.cos(),
            cy + outer_r * a.sin(),
            1.4,
            primary.with_alpha(0.55),
        );
        let mid_a = to_rad(i as f64 * 30.0 + 15.0);
        let mid_r = (outer_r + inner_z) * 0.5;
        let sign_col = match i % 4 {
            0 => gold,
            1 => Color4::rgb(102, 224, 154),
            2 => accent,
            _ => primary,
        };
        draw_text_aa(
            img,
            sign_abbr(i as u8),
            cx + mid_r * mid_a.cos(),
            cy + mid_r * mid_a.sin() - 5.5,
            11.0,
            sign_col,
            true,
        );
    }

    // House cusps when located
    if has_location && analysis.cusps.len() >= 13 {
        for i in 1..=12 {
            let a = to_rad(analysis.cusps[i]);
            let is_angle = matches!(i, 1 | 4 | 7 | 10);
            draw_line_aa(
                img,
                cx + inner_h * a.cos(),
                cy + inner_h * a.sin(),
                cx + inner_z * a.cos(),
                cy + inner_z * a.sin(),
                if is_angle { 2.2 } else { 1.1 },
                if i == 1 || i == 7 {
                    accent.with_alpha(0.85)
                } else if is_angle {
                    gold.with_alpha(0.85)
                } else {
                    muted.with_alpha(0.45)
                },
            );
        }
    }

    // Aspect chords inside core
    for asp in analysis.aspects.iter().take(18) {
        let Some(pa) = analysis.planets.iter().find(|p| p.name == asp.body_a) else {
            continue;
        };
        let Some(pb) = analysis.planets.iter().find(|p| p.name == asp.body_b) else {
            continue;
        };
        let col = match asp.aspect_name.as_str() {
            "Conjunction" => gold,
            "Trine" | "Sextile" => accent,
            "Square" | "Opposition" => Color4::rgb(255, 102, 134),
            _ => primary,
        };
        let aa = to_rad(pa.lon);
        let ab = to_rad(pb.lon);
        let chord_r = inner_h * 0.72;
        draw_line_aa(
            img,
            cx + chord_r * aa.cos(),
            cy + chord_r * aa.sin(),
            cx + chord_r * ab.cos(),
            cy + chord_r * ab.sin(),
            1.4,
            col.with_alpha(0.55),
        );
    }

    // Planet pins & glyphs
    for p in &analysis.planets {
        let a = to_rad(p.lon);
        fill_circle_aa(
            img,
            cx + inner_h * a.cos(),
            cy + inner_h * a.sin(),
            3.0,
            if p.is_retrograde { gold } else { accent },
        );
        draw_planet_glyph_aa(
            img,
            p.id,
            cx + planet_r * a.cos(),
            cy + planet_r * a.sin(),
            10.5,
            text,
        );
    }

    // Optional outer biwheel planets (for synastry_spark)
    if let Some(sec) = secondary {
        let outer_ring = outer_r + 6.0;
        for p in &sec.planets {
            let a = to_rad(p.lon);
            fill_circle_aa(
                img,
                cx + outer_ring * a.cos(),
                cy + outer_ring * a.sin(),
                4.2,
                gold,
            );
        }
    }

    // Bottom title pill banner
    let pill_w = (w * 0.84).min(430.0);
    let pill_h = 56.0;
    let pill_x = cx - pill_w * 0.5;
    let pill_y = h - pill_h - 14.0;
    fill_rounded_rect_aa(img, pill_x, pill_y, pill_w, pill_h, 16.0, bg);
    stroke_rounded_rect_aa(
        img,
        pill_x,
        pill_y,
        pill_w,
        pill_h,
        16.0,
        1.8,
        accent.with_alpha(0.8),
    );
    draw_text_aa(img, title, cx, pill_y + 11.0, 14.0, text, true);
    draw_text_aa(img, subtitle, cx, pill_y + 32.0, 10.5, gold, true);
}

fn draw_big_three_badge_artwork(
    img: &mut RgbaImage,
    analysis: &FullChartAnalysis,
    has_location: bool,
    title: &str,
) {
    let w = img.width() as f32;
    let h = img.height() as f32;
    let bg = Color4::rgb(14, 17, 29);
    let card = Color4::rgb(24, 30, 50);
    let accent = Color4::rgb(0, 240, 255);
    let gold = Color4::rgb(245, 200, 91);
    let primary = Color4::rgb(138, 114, 255);
    let text = Color4::rgb(242, 247, 255);

    fill_rounded_rect_aa(img, 24.0, 32.0, w - 48.0, h - 64.0, 42.0, bg);
    stroke_rounded_rect_aa(
        img,
        24.0,
        32.0,
        w - 48.0,
        h - 64.0,
        42.0,
        2.5,
        gold.with_alpha(0.85),
    );
    draw_text_aa(img, title, w * 0.5, 58.0, 16.0, accent, true);
    draw_line_aa(
        img,
        56.0,
        88.0,
        w - 56.0,
        88.0,
        1.5,
        primary.with_alpha(0.55),
    );

    let sun = analysis.planets.iter().find(|p| p.id == 0);
    let moon = analysis.planets.iter().find(|p| p.id == 1);
    let row_y = [118.0, 224.0, 330.0];

    let rows: [(i32, &str, String, Color4); 3] = [
        (
            0,
            "SUN",
            sun.map(|p| format!("{} {:02}D{:02}M", sign_abbr(p.sign_index), p.deg, p.min))
                .unwrap_or_else(|| "---".to_string()),
            gold,
        ),
        (
            1,
            "MOON",
            moon.map(|p| format!("{} {:02}D{:02}M", sign_abbr(p.sign_index), p.deg, p.min))
                .unwrap_or_else(|| "---".to_string()),
            accent,
        ),
        (
            2,
            "RISING",
            if has_location && analysis.cusps.len() >= 13 {
                let si = ((analysis.asc / 30.0).floor() as u8) % 12;
                let deg = (analysis.asc % 30.0).floor() as u8;
                let min = (((analysis.asc % 30.0) - deg as f64) * 60.0).floor() as u8;
                format!("{} {:02}D{:02}M", sign_abbr(si), deg, min)
            } else {
                "HOUSELESS SKY".to_string()
            },
            primary,
        ),
    ];

    for (idx, (pid, label, val, col)) in rows.iter().enumerate() {
        let y = row_y[idx];
        fill_rounded_rect_aa(img, 46.0, y, w - 92.0, 82.0, 22.0, card);
        stroke_rounded_rect_aa(
            img,
            46.0,
            y,
            w - 92.0,
            82.0,
            22.0,
            1.6,
            col.with_alpha(0.75),
        );
        if idx < 2 {
            draw_planet_glyph_aa(img, *pid, 92.0, y + 41.0, 18.0, *col);
        } else {
            draw_text_aa(img, "ASC", 92.0, y + 32.0, 17.0, *col, true);
        }
        draw_text_aa(
            img,
            label,
            134.0,
            y + 18.0,
            12.0,
            Color4::rgb(160, 174, 200),
            false,
        );
        draw_text_aa(img, val, 134.0, y + 40.0, 20.0, text, false);
    }

    draw_text_aa(
        img,
        "PARABOLA ASTROLOGY",
        w * 0.5,
        h - 62.0,
        11.0,
        Color4::rgb(156, 170, 196),
        true,
    );
}

pub fn lunar_phase_summary(sun_lon: f64, moon_lon: f64) -> (f64, f64, &'static str) {
    let phase_deg = (moon_lon - sun_lon).rem_euclid(360.0);
    let illum_pct = (1.0 - phase_deg.to_radians().cos()) * 50.0;
    let name = if phase_deg < 22.5 || phase_deg >= 337.5 {
        "New Moon"
    } else if phase_deg < 67.5 {
        "Waxing Crescent"
    } else if phase_deg < 112.5 {
        "First Quarter"
    } else if phase_deg < 157.5 {
        "Waxing Gibbous"
    } else if phase_deg < 202.5 {
        "Full Moon"
    } else if phase_deg < 247.5 {
        "Waning Gibbous"
    } else if phase_deg < 292.5 {
        "Last Quarter"
    } else {
        "Waning Crescent"
    };
    (phase_deg, illum_pct, name)
}

fn draw_moon_phase_artwork(img: &mut RgbaImage, analysis: &FullChartAnalysis, title: &str) {
    let w = img.width() as f32;
    let h = img.height() as f32;
    let cx = w * 0.5;
    let cy = h * 0.43;
    let orb_r = w.min(h) * 0.30;

    let bg = Color4::rgb(12, 16, 28);
    let gold = Color4::rgb(245, 212, 118);
    let accent = Color4::rgb(0, 240, 255);
    let lit = Color4::rgb(240, 244, 252);
    let dark = Color4::rgb(26, 33, 56);

    fill_circle_aa(img, cx, cy, orb_r + 22.0, bg);
    stroke_circle_aa(img, cx, cy, orb_r + 18.0, 2.2, accent.with_alpha(0.7));

    let sun_lon = analysis
        .planets
        .iter()
        .find(|p| p.id == 0)
        .map(|p| p.lon)
        .unwrap_or(0.0);
    let moon_lon = analysis
        .planets
        .iter()
        .find(|p| p.id == 1)
        .map(|p| p.lon)
        .unwrap_or(180.0);
    let (phase_deg, illum_pct, _) = lunar_phase_summary(sun_lon, moon_lon);
    let angle_rad = phase_deg.to_radians() as f32;

    // Illuminated Moon spherical terminator pixel shader inside orb_r
    let x0 = (cx - orb_r - 2.0).floor().max(0.0) as i32;
    let y0 = (cy - orb_r - 2.0).floor().max(0.0) as i32;
    let x1 = (cx + orb_r + 2.0).ceil().min(w - 1.0) as i32;
    let y1 = (cy + orb_r + 2.0).ceil().min(h - 1.0) as i32;
    let lx = angle_rad.sin();
    let lz = -angle_rad.cos();

    for py in y0..=y1 {
        let ny = ((py as f32 + 0.5) - cy) / orb_r;
        for px in x0..=x1 {
            let nx = ((px as f32 + 0.5) - cx) / orb_r;
            let r2 = nx * nx + ny * ny;
            if r2 > 1.05 {
                continue;
            }
            let edge_cov = (1.0 - r2.sqrt()).mul_add(orb_r, 0.75).clamp(0.0, 1.0);
            if r2 <= 1.0 {
                let nz = (1.0 - r2).sqrt();
                let ndotl = (nx * lx + nz * lz).clamp(0.0, 1.0);
                let shade = ndotl.powf(0.55);
                let r = dark.r as f32 + (lit.r as f32 - dark.r as f32) * shade;
                let g = dark.g as f32 + (lit.g as f32 - dark.g as f32) * shade;
                let b = dark.b as f32 + (lit.b as f32 - dark.b as f32) * shade;
                blend_px(
                    img,
                    px,
                    py,
                    Color4::rgb(r.round() as u8, g.round() as u8, b.round() as u8),
                    edge_cov,
                );
            }
        }
    }

    let moon_sign = analysis
        .planets
        .iter()
        .find(|p| p.id == 1)
        .map(|p| format!("{} {:02}D", sign_abbr(p.sign_index), p.deg))
        .unwrap_or_else(|| "MOON".to_string());

    let pill_w = (w * 0.84).min(420.0);
    let pill_x = cx - pill_w * 0.5;
    let pill_y = h - 98.0;
    fill_rounded_rect_aa(img, pill_x, pill_y, pill_w, 72.0, 20.0, bg);
    stroke_rounded_rect_aa(img, pill_x, pill_y, pill_w, 72.0, 20.0, 2.0, gold);
    draw_text_aa(img, title, cx, pill_y + 12.0, 15.0, gold, true);
    draw_text_aa(
        img,
        &format!("{}% LIT | {}", illum_pct.round() as i32, moon_sign),
        cx,
        pill_y + 39.0,
        14.0,
        lit,
        true,
    );
}

fn draw_transit_alert_artwork(
    img: &mut RgbaImage,
    analysis: &FullChartAnalysis,
    title: &str,
    subtitle: &str,
) {
    let w = img.width() as f32;
    let h = img.height() as f32;
    let cx = w * 0.5;
    let cy = h * 0.5;
    let bg = Color4::rgb(17, 15, 31);
    let warn = Color4::rgb(255, 179, 71);
    let accent = Color4::rgb(0, 240, 255);
    let text = Color4::rgb(245, 247, 255);

    fill_circle_aa(img, cx, cy, w * 0.43, bg);
    stroke_circle_aa(img, cx, cy, w * 0.40, 3.0, warn);
    stroke_circle_aa(img, cx, cy, w * 0.35, 1.4, accent.with_alpha(0.65));

    // Saturn + Sun alert crest
    draw_planet_glyph_aa(img, 6, cx - 54.0, cy - 64.0, 30.0, warn);
    draw_planet_glyph_aa(img, 0, cx + 54.0, cy - 64.0, 26.0, accent);

    draw_text_aa(img, title, cx, cy + 4.0, 18.0, warn, true);
    draw_text_aa(img, subtitle, cx, cy + 36.0, 12.5, text, true);

    if let Some(tightest) = analysis.aspects.first() {
        draw_text_aa(
            img,
            &format!(
                "{} / {} {:.2}D",
                tightest.body_a.to_uppercase(),
                tightest.body_b.to_uppercase(),
                tightest.orb_deg
            ),
            cx,
            cy + 68.0,
            12.0,
            accent,
            true,
        );
    }
}

// ─── Social stickers: retrogrades, returns, lunations & aspects ───────────────

#[derive(Clone, Copy)]
enum SocialIcon {
    /// A planet glyph by body id (see `draw_planet_glyph_aa`).
    Planet(i32),
    Sparkles,
    Skull,
    BrokenHeart,
    MarsBattery,
    Saturn,
    Eclipse,
    VoidMoon,
    Conjunction,
    Sextile,
    Square,
    Trine,
    Opposition,
}

#[derive(Clone, Copy)]
struct SocialSticker {
    id: &'static str,
    chip_title: &'static str,
    banner: &'static str,
    tagline: &'static str,
    /// Body id and the tagline used while that body is actually direct (live sky check).
    live_rx: Option<(i32, &'static str)>,
    art_alt: &'static str,
    icon: SocialIcon,
    inner: Color4,
    outer: Color4,
    accent: Color4,
}

const SOCIAL_STICKERS: &[SocialSticker] = &[
    SocialSticker {
        id: "mercury_retrograde",
        chip_title: "Mercury Retrograde 💀",
        banner: "MERCURY RX",
        tagline: "RIP MY GROUP CHAT",
        live_rx: Some((2, "MERCURY DIRECT • NO EXCUSES")),
        art_alt: "a bone-white skull with glowing cyan eyes beside the Mercury glyph and a retrograde mark",
        icon: SocialIcon::Skull,
        inner: Color4::rgb(64, 46, 104),
        outer: Color4::rgb(14, 10, 28),
        accent: Color4::rgb(0, 240, 255),
    },
    SocialSticker {
        id: "venus_retrograde",
        chip_title: "Venus Retrograde 💔",
        banner: "VENUS RX",
        tagline: "DO NOT TEXT YOUR EX",
        live_rx: Some((3, "VENUS DIRECT • TEXT THEM BACK")),
        art_alt: "a cracked pink heart beside the Venus glyph and a retrograde mark",
        icon: SocialIcon::BrokenHeart,
        inner: Color4::rgb(104, 30, 76),
        outer: Color4::rgb(26, 8, 24),
        accent: Color4::rgb(255, 150, 196),
    },
    SocialSticker {
        id: "mars_retrograde",
        chip_title: "Mars Retrograde 🪫",
        banner: "MARS RX",
        tagline: "RAGE ON LOW BATTERY",
        live_rx: Some((4, "MARS DIRECT • FULL SEND")),
        art_alt: "the Mars glyph above a nearly empty battery with one red bar",
        icon: SocialIcon::MarsBattery,
        inner: Color4::rgb(112, 32, 26),
        outer: Color4::rgb(28, 8, 10),
        accent: Color4::rgb(255, 128, 84),
    },
    SocialSticker {
        id: "saturn_return",
        chip_title: "Saturn Return 🪐",
        banner: "SATURN RETURN",
        tagline: "CHARACTER DEVELOPMENT ARC",
        live_rx: None,
        art_alt: "a golden ringed Saturn with sparkles",
        icon: SocialIcon::Saturn,
        inner: Color4::rgb(86, 66, 34),
        outer: Color4::rgb(20, 16, 10),
        accent: Color4::rgb(245, 200, 91),
    },
    SocialSticker {
        id: "eclipse_season",
        chip_title: "Eclipse Season 🌑",
        banner: "ECLIPSE SEASON",
        tagline: "PLOT TWIST INCOMING!",
        live_rx: None,
        art_alt: "a black eclipsed disc ringed by a glowing golden corona with a diamond-ring flash",
        icon: SocialIcon::Eclipse,
        inner: Color4::rgb(46, 28, 12),
        outer: Color4::rgb(8, 6, 4),
        accent: Color4::rgb(255, 194, 96),
    },
    SocialSticker {
        id: "void_of_course",
        chip_title: "Void of Course Moon 🌙",
        banner: "VOID OF COURSE",
        tagline: "DON'T SIGN ANYTHING",
        live_rx: None,
        art_alt: "a sleepy crescent Moon drifting off with three Zs",
        icon: SocialIcon::VoidMoon,
        inner: Color4::rgb(36, 50, 96),
        outer: Color4::rgb(10, 14, 30),
        accent: Color4::rgb(176, 194, 255),
    },
    SocialSticker {
        id: "aspect_conjunction",
        chip_title: "Conjunction ☌",
        banner: "CONJUNCT",
        tagline: "BASICALLY THE SAME PERSON",
        live_rx: None,
        art_alt: "the conjunction glyph, a circle with a rising stroke, in a warm golden glow",
        icon: SocialIcon::Conjunction,
        inner: Color4::rgb(92, 70, 30),
        outer: Color4::rgb(22, 16, 8),
        accent: Color4::rgb(245, 200, 91),
    },
    SocialSticker {
        id: "aspect_sextile",
        chip_title: "Sextile ✶",
        banner: "SEXTILE",
        tagline: "GREEN LIGHTS ONLY",
        live_rx: None,
        art_alt: "the six-pointed sextile star in a soft green glow",
        icon: SocialIcon::Sextile,
        inner: Color4::rgb(22, 84, 64),
        outer: Color4::rgb(6, 22, 18),
        accent: Color4::rgb(102, 224, 154),
    },
    SocialSticker {
        id: "aspect_square",
        chip_title: "Square □",
        banner: "SQUARE",
        tagline: "FRICTION BUILDS CHARACTER",
        live_rx: None,
        art_alt: "the square aspect glyph with a lightning bolt striking through it",
        icon: SocialIcon::Square,
        inner: Color4::rgb(108, 28, 50),
        outer: Color4::rgb(26, 6, 14),
        accent: Color4::rgb(255, 102, 134),
    },
    SocialSticker {
        id: "aspect_trine",
        chip_title: "Trine △",
        banner: "TRINE",
        tagline: "IT'S GIVING EASE",
        live_rx: None,
        art_alt: "the trine triangle with sparkles at each point in a cool blue glow",
        icon: SocialIcon::Trine,
        inner: Color4::rgb(16, 70, 104),
        outer: Color4::rgb(6, 16, 30),
        accent: Color4::rgb(0, 240, 255),
    },
    SocialSticker {
        id: "aspect_opposition",
        chip_title: "Opposition ☍",
        banner: "OPPOSITION",
        tagline: "OPPOSITES ATTRACT",
        live_rx: None,
        art_alt: "the opposition glyph, two circles joined across a line, in a violet glow",
        icon: SocialIcon::Opposition,
        inner: Color4::rgb(60, 44, 120),
        outer: Color4::rgb(14, 10, 32),
        accent: Color4::rgb(170, 150, 255),
    },
];

/// Blank canvas for Sticker Studio; not in the template list or default pack.
const CUSTOM_STICKER: SocialSticker = SocialSticker {
    id: "custom",
    chip_title: "Custom ✨",
    banner: "YOUR TEXT HERE",
    tagline: "MADE IN PARABOLA",
    live_rx: None,
    art_alt: "a cluster of sparkles",
    icon: SocialIcon::Sparkles,
    inner: Color4::rgb(60, 44, 120),
    outer: Color4::rgb(14, 10, 32),
    accent: Color4::rgb(170, 150, 255),
};

fn social_sticker(id: &str) -> Option<&'static SocialSticker> {
    SOCIAL_STICKERS
        .iter()
        .chain(std::iter::once(&CUSTOM_STICKER))
        .find(|s| s.id == id)
}

/// Icons Sticker Studio can put on a sticker.
pub const STICKER_ICON_IDS: &[&str] = &[
    "sparkles", "skull", "broken_heart", "low_battery", "saturn", "eclipse", "sleepy_moon",
    "conjunction", "sextile", "square", "trine", "opposition", "glyph_sun", "glyph_moon",
    "glyph_mercury", "glyph_venus", "glyph_mars", "glyph_jupiter", "glyph_saturn",
    "glyph_uranus", "glyph_neptune", "glyph_pluto", "glyph_chiron",
];

fn parse_sticker_icon(id: &str) -> Option<(SocialIcon, &'static str)> {
    const GLYPHS: [(&str, i32, &str); 11] = [
        ("sun", 0, "the Sun glyph"),
        ("moon", 1, "the Moon glyph"),
        ("mercury", 2, "the Mercury glyph"),
        ("venus", 3, "the Venus glyph"),
        ("mars", 4, "the Mars glyph"),
        ("jupiter", 5, "the Jupiter glyph"),
        ("saturn", 6, "the Saturn glyph"),
        ("uranus", 7, "the Uranus glyph"),
        ("neptune", 8, "the Neptune glyph"),
        ("pluto", 9, "the Pluto glyph"),
        ("chiron", 15, "the Chiron glyph"),
    ];
    let id = id.trim().to_ascii_lowercase();
    if let Some(name) = id.strip_prefix("glyph_") {
        return GLYPHS
            .iter()
            .find(|g| g.0 == name)
            .map(|g| (SocialIcon::Planet(g.1), g.2));
    }
    Some(match id.as_str() {
        "sparkles" => (SocialIcon::Sparkles, "a cluster of sparkles"),
        "skull" => (SocialIcon::Skull, "a bone-white skull with glowing eyes"),
        "broken_heart" => (SocialIcon::BrokenHeart, "a cracked pink heart"),
        "low_battery" => (SocialIcon::MarsBattery, "a nearly empty battery under the Mars glyph"),
        "saturn" => (SocialIcon::Saturn, "a golden ringed Saturn"),
        "eclipse" => (SocialIcon::Eclipse, "an eclipsed disc with a glowing corona"),
        "sleepy_moon" => (SocialIcon::VoidMoon, "a sleepy crescent Moon with three Zs"),
        "conjunction" => (SocialIcon::Conjunction, "the conjunction glyph"),
        "sextile" => (SocialIcon::Sextile, "the six-pointed sextile star"),
        "square" => (SocialIcon::Square, "the square glyph struck by a lightning bolt"),
        "trine" => (SocialIcon::Trine, "the trine triangle with sparkles"),
        "opposition" => (SocialIcon::Opposition, "the opposition glyph"),
        _ => return None,
    })
}

/// Applies Sticker Studio's icon and accent overrides to a base design.
fn customize_social(base: &SocialSticker, req: &RenderStickerRequest) -> Result<SocialSticker, String> {
    let mut s = *base;
    if let Some(id) = req.icon.as_deref().filter(|i| !i.trim().is_empty()) {
        let (icon, alt) = parse_sticker_icon(id).ok_or_else(|| {
            format!("Unknown sticker icon '{id}'. Expected one of: {}", STICKER_ICON_IDS.join(", "))
        })?;
        s.icon = icon;
        s.art_alt = alt;
    }
    if let Some(argb) = req.accent_argb {
        let accent = Color4::rgb((argb >> 16) as u8, (argb >> 8) as u8, argb as u8);
        s.accent = accent;
        s.inner = mix_color(Color4::rgb(10, 8, 20), accent, 0.42);
        s.outer = mix_color(Color4::rgb(6, 5, 12), accent, 0.08);
    }
    Ok(s)
}

/// `(tagline, live sky sentence for alt text)`; retrograde stickers check the real sky.
fn social_live_tagline(s: &SocialSticker, analysis: &FullChartAnalysis) -> (&'static str, String) {
    let Some((body, direct_tag)) = s.live_rx else {
        return (s.tagline, String::new());
    };
    match analysis.planets.iter().find(|p| p.id == body) {
        Some(p) => {
            let state = if p.is_retrograde {
                "retrograde"
            } else {
                "direct"
            };
            let line = format!(
                " {} is {state} in {} right now.",
                p.name,
                sign_full_name(p.sign_index)
            );
            (
                if p.is_retrograde {
                    s.tagline
                } else {
                    direct_tag
                },
                line,
            )
        }
        None => (s.tagline, String::new()),
    }
}

fn mix_color(a: Color4, b: Color4, t: f32) -> Color4 {
    let l = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t).round() as u8;
    Color4::rgba(l(a.r, b.r), l(a.g, b.g), l(a.b, b.b), l(a.a, b.a))
}

fn fill_radial_disc(img: &mut RgbaImage, cx: f32, cy: f32, r: f32, inner: Color4, outer: Color4) {
    let x0 = (cx - r - 1.0).floor().max(0.0) as i32;
    let y0 = (cy - r - 1.0).floor().max(0.0) as i32;
    let x1 = (cx + r + 1.0).ceil().min(img.width() as f32 - 1.0) as i32;
    let y1 = (cy + r + 1.0).ceil().min(img.height() as f32 - 1.0) as i32;
    for py in y0..=y1 {
        for px in x0..=x1 {
            let d = (px as f32 + 0.5 - cx).hypot(py as f32 + 0.5 - cy);
            let cov = (r - d + 0.5).clamp(0.0, 1.0);
            if cov > 0.0 {
                blend_px(
                    img,
                    px,
                    py,
                    mix_color(inner, outer, (d / r).clamp(0.0, 1.0)),
                    cov,
                );
            }
        }
    }
}

fn polygon_sdf(px: f32, py: f32, pts: &[(f32, f32)]) -> f32 {
    let mut d = f32::MAX;
    let mut inside = false;
    let mut j = pts.len() - 1;
    for i in 0..pts.len() {
        let (ax, ay) = pts[j];
        let (bx, by) = pts[i];
        d = d.min(dist_point_to_seg(px, py, ax, ay, bx, by));
        if (by > py) != (ay > py) && px < (ax - bx) * (py - by) / (ay - by) + bx {
            inside = !inside;
        }
        j = i;
    }
    if inside { -d } else { d }
}

fn fill_polygon_aa(img: &mut RgbaImage, pts: &[(f32, f32)], c: Color4) {
    if pts.len() < 3 {
        return;
    }
    let (mut x0, mut y0, mut x1, mut y1) = (f32::MAX, f32::MAX, f32::MIN, f32::MIN);
    for &(x, y) in pts {
        (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x), y1.max(y));
    }
    rasterize_sdf_aa(img, x0, y0, x1, y1, 0.0, c, |fx, fy| {
        polygon_sdf(fx, fy, pts)
    });
}

fn draw_polyline_aa(img: &mut RgbaImage, pts: &[(f32, f32)], thickness: f32, c: Color4) {
    for seg in pts.windows(2) {
        draw_line_aa(img, seg[0].0, seg[0].1, seg[1].0, seg[1].1, thickness, c);
    }
}

/// Four-point twinkle star.
fn draw_sparkle(img: &mut RgbaImage, cx: f32, cy: f32, r: f32, c: Color4) {
    let pts: Vec<(f32, f32)> = (0..8)
        .map(|i| {
            let a = (i as f32 * 45.0 - 90.0).to_radians();
            let rr = if i % 2 == 0 { r } else { r * 0.26 };
            (cx + rr * a.cos(), cy + rr * a.sin())
        })
        .collect();
    fill_polygon_aa(img, &pts, c);
}

/// Prescription-style retrograde mark: an R with a stroke through its leg.
fn draw_rx_mark(img: &mut RgbaImage, x: f32, y: f32, h: f32, c: Color4) {
    draw_text_aa(img, "R", x, y, h, c, true);
    let cw = h * 0.56;
    draw_line_aa(
        img,
        x - cw * 0.05,
        y + h * 1.05,
        x + cw * 0.8,
        y + h * 0.62,
        (h * 0.115).max(1.25),
        c,
    );
}

/// Text centred at `cx`, shrunk to fit `max_w` with the stroke font's advance (0.56 * 1.32).
fn draw_text_fit(
    img: &mut RgbaImage,
    text: &str,
    cx: f32,
    y: f32,
    char_h: f32,
    max_w: f32,
    c: Color4,
) -> f32 {
    let n = text.chars().count().max(1) as f32;
    let h = char_h.min(max_w / (n * 0.56 * 1.32));
    draw_text_aa(img, text, cx, y + (char_h - h) * 0.5, h, c, true);
    h
}

fn draw_social_icon(img: &mut RgbaImage, s: &SocialSticker, cx: f32, cy: f32, u: f32) {
    let white = Color4::rgb(246, 244, 255);
    let a = s.accent;
    let bg = s.outer;
    let stroke = u * 0.14;
    let glow = |img: &mut RgbaImage, r: f32| {
        fill_radial_disc(img, cx, cy, r, a.with_alpha(0.42), a.with_alpha(0.0))
    };
    match s.icon {
        SocialIcon::Planet(id) => {
            glow(img, u * 1.2);
            draw_planet_glyph_aa(img, id, cx, cy, u * 0.85, white);
            draw_sparkle(img, cx + u * 0.95, cy - u * 0.85, u * 0.2, a);
            draw_sparkle(img, cx - u * 1.0, cy + u * 0.75, u * 0.14, white);
        }
        SocialIcon::Sparkles => {
            glow(img, u * 1.2);
            draw_sparkle(img, cx - u * 0.12, cy + u * 0.05, u * 0.72, white);
            draw_sparkle(img, cx + u * 0.62, cy - u * 0.55, u * 0.3, a);
            draw_sparkle(img, cx - u * 0.72, cy - u * 0.62, u * 0.2, a);
            draw_sparkle(img, cx + u * 0.55, cy + u * 0.68, u * 0.16, white);
        }
        SocialIcon::Skull => {
            let bone = Color4::rgb(244, 238, 224);
            let shade = Color4::rgb(200, 192, 176);
            let (sx, sy) = (cx - u * 0.12, cy + u * 0.05);
            fill_circle_aa(img, sx, sy - u * 0.18, u * 0.78, bone);
            fill_rounded_rect_aa(
                img,
                sx - u * 0.46,
                sy + u * 0.3,
                u * 0.92,
                u * 0.55,
                u * 0.16,
                bone,
            );
            fill_circle_aa(
                img,
                sx - u * 0.12,
                sy - u * 0.62,
                u * 0.16,
                white.with_alpha(0.7),
            );
            draw_line_aa(
                img,
                sx - u * 0.46,
                sy + u * 0.62,
                sx + u * 0.46,
                sy + u * 0.62,
                u * 0.03,
                shade,
            );
            for (ex, er) in [(-0.3, 0.22), (0.3, 0.22)] {
                fill_circle_aa(img, sx + u * ex, sy - u * 0.1, u * er, bg);
                fill_circle_aa(img, sx + u * ex, sy - u * 0.1, u * 0.07, a);
            }
            fill_polygon_aa(
                img,
                &[
                    (sx, sy + u * 0.14),
                    (sx - u * 0.1, sy + u * 0.34),
                    (sx + u * 0.1, sy + u * 0.34),
                ],
                bg,
            );
            for k in -2..=2 {
                let tx = sx + k as f32 * u * 0.17;
                draw_line_aa(img, tx, sy + u * 0.5, tx, sy + u * 0.8, u * 0.05, bg);
            }
            draw_planet_glyph_aa(img, 2, cx + u * 0.95, cy - u * 0.8, u * 0.3, a);
            draw_rx_mark(img, cx + u * 0.95, cy - u * 0.38, u * 0.3, a);
            draw_sparkle(img, cx - u * 1.0, cy - u * 0.75, u * 0.16, white);
        }
        SocialIcon::BrokenHeart => {
            let pink = Color4::rgb(255, 92, 146);
            let (hx, hy) = (cx - u * 0.1, cy);
            fill_circle_aa(img, hx - u * 0.42, hy - u * 0.3, u * 0.5, pink);
            fill_circle_aa(img, hx + u * 0.42, hy - u * 0.3, u * 0.5, pink);
            fill_polygon_aa(
                img,
                &[
                    (hx - u * 0.9, hy - u * 0.16),
                    (hx + u * 0.9, hy - u * 0.16),
                    (hx, hy + u * 0.92),
                ],
                pink,
            );
            draw_arc_aa(
                img,
                hx - u * 0.42,
                hy - u * 0.3,
                u * 0.32,
                200.0,
                260.0,
                u * 0.08,
                white.with_alpha(0.6),
            );
            draw_polyline_aa(
                img,
                &[
                    (hx, hy - u * 0.62),
                    (hx - u * 0.14, hy - u * 0.28),
                    (hx + u * 0.12, hy + u * 0.02),
                    (hx - u * 0.1, hy + u * 0.36),
                    (hx + u * 0.02, hy + u * 0.95),
                ],
                u * 0.11,
                bg,
            );
            draw_planet_glyph_aa(img, 3, cx + u * 0.98, cy - u * 0.82, u * 0.3, a);
            draw_rx_mark(img, cx + u * 0.98, cy - u * 0.4, u * 0.3, a);
            draw_sparkle(img, cx - u * 1.0, cy - u * 0.85, u * 0.15, white);
        }
        SocialIcon::MarsBattery => {
            let red = Color4::rgb(255, 64, 64);
            let (bx, by, bw, bh) = (cx - u * 0.82, cy + u * 0.02, u * 1.48, u * 0.72);
            stroke_rounded_rect_aa(img, bx, by, bw, bh, u * 0.16, u * 0.11, white);
            fill_rounded_rect_aa(
                img,
                bx + bw + u * 0.04,
                by + bh * 0.3,
                u * 0.14,
                bh * 0.4,
                u * 0.05,
                white,
            );
            fill_rounded_rect_aa(
                img,
                bx + u * 0.14,
                by + u * 0.14,
                u * 0.24,
                bh - u * 0.28,
                u * 0.05,
                red,
            );
            draw_planet_glyph_aa(img, 4, cx - u * 0.1, cy - u * 0.62, u * 0.42, a);
            draw_rx_mark(img, cx + u * 0.55, cy - u * 0.9, u * 0.3, a);
        }
        SocialIcon::Saturn => {
            let tilt = (-18.0f32).to_radians();
            let ring = |img: &mut RgbaImage, t0: f32, t1: f32, w: f32, c: Color4| {
                let pts: Vec<(f32, f32)> = (0..=40)
                    .map(|i| {
                        let t = (t0 + (t1 - t0) * i as f32 / 40.0).to_radians();
                        let (ex, ey) = (u * 1.2 * t.cos(), u * 0.34 * t.sin());
                        (
                            cx + ex * tilt.cos() - ey * tilt.sin(),
                            cy + ex * tilt.sin() + ey * tilt.cos(),
                        )
                    })
                    .collect();
                draw_polyline_aa(img, &pts, w, c);
            };
            ring(img, 180.0, 360.0, u * 0.1, a.with_alpha(0.85));
            fill_radial_disc(
                img,
                cx - u * 0.15,
                cy - u * 0.15,
                u * 0.78,
                Color4::rgb(255, 226, 150),
                Color4::rgb(190, 120, 50),
            );
            ring(img, 0.0, 180.0, u * 0.1, a);
            ring(img, 0.0, 180.0, u * 0.03, white.with_alpha(0.7));
            draw_sparkle(img, cx + u * 1.0, cy - u * 0.8, u * 0.2, white);
            draw_sparkle(img, cx - u * 1.05, cy + u * 0.7, u * 0.14, a);
        }
        SocialIcon::Eclipse => {
            fill_radial_disc(img, cx, cy, u * 1.25, a.with_alpha(0.75), a.with_alpha(0.0));
            fill_circle_aa(img, cx, cy, u * 0.68, Color4::rgb(6, 5, 4));
            stroke_circle_aa(img, cx, cy, u * 0.69, u * 0.04, Color4::rgb(255, 236, 190));
            fill_circle_aa(img, cx + u * 0.48, cy - u * 0.49, u * 0.09, white);
            draw_sparkle(img, cx + u * 0.48, cy - u * 0.49, u * 0.42, white);
        }
        SocialIcon::VoidMoon => {
            let pale = Color4::rgb(236, 238, 255);
            let (mx, my, r) = (cx - u * 0.2, cy + u * 0.1, u * 0.78);
            let (bx, by, br) = (mx + u * 0.36, my - u * 0.24, u * 0.68);
            rasterize_sdf_aa(img, mx - r, my - r, mx + r, my + r, 0.0, pale, |fx, fy| {
                ((fx - mx).hypot(fy - my) - r).max(br - (fx - bx).hypot(fy - by))
            });
            draw_text_aa(img, "Z", cx + u * 0.55, cy - u * 0.2, u * 0.26, a, true);
            draw_text_aa(img, "Z", cx + u * 0.82, cy - u * 0.62, u * 0.34, a, true);
            draw_text_aa(img, "Z", cx + u * 1.1, cy - u * 1.08, u * 0.42, a, true);
            draw_sparkle(img, cx - u * 0.9, cy - u * 0.85, u * 0.14, white);
        }
        SocialIcon::Conjunction => {
            glow(img, u * 1.2);
            stroke_circle_aa(img, cx - u * 0.18, cy + u * 0.24, u * 0.4, stroke, white);
            draw_line_aa(
                img,
                cx + u * 0.1,
                cy - u * 0.04,
                cx + u * 0.68,
                cy - u * 0.62,
                stroke,
                white,
            );
            draw_sparkle(img, cx + u * 0.78, cy - u * 0.72, u * 0.22, a);
        }
        SocialIcon::Sextile => {
            glow(img, u * 1.2);
            for k in 0..3 {
                let ang = (90.0 + 60.0 * k as f32).to_radians();
                let (dx, dy) = (u * 0.78 * ang.cos(), u * 0.78 * ang.sin());
                draw_line_aa(img, cx - dx, cy - dy, cx + dx, cy + dy, stroke, white);
            }
            fill_circle_aa(img, cx, cy, u * 0.12, a);
        }
        SocialIcon::Square => {
            glow(img, u * 1.2);
            stroke_rounded_rect_aa(
                img,
                cx - u * 0.62,
                cy - u * 0.62,
                u * 1.24,
                u * 1.24,
                u * 0.06,
                stroke,
                white,
            );
            let bolt = [
                (0.18, -0.9),
                (-0.32, 0.1),
                (-0.02, 0.1),
                (-0.18, 0.9),
                (0.34, -0.14),
                (0.04, -0.14),
            ];
            let pts: Vec<(f32, f32)> = bolt
                .iter()
                .map(|&(x, y)| (cx + u * x, cy + u * y))
                .collect();
            fill_polygon_aa(img, &pts, a);
        }
        SocialIcon::Trine => {
            glow(img, u * 1.2);
            let verts: Vec<(f32, f32)> = [-90.0f32, 30.0, 150.0]
                .iter()
                .map(|d| {
                    (
                        cx + u * 0.82 * d.to_radians().cos(),
                        cy + u * 0.12 + u * 0.82 * d.to_radians().sin(),
                    )
                })
                .collect();
            draw_polyline_aa(
                img,
                &[verts[0], verts[1], verts[2], verts[0]],
                stroke,
                white,
            );
            for &(vx, vy) in &verts {
                draw_sparkle(img, vx, vy, u * 0.2, a);
            }
        }
        SocialIcon::Opposition => {
            glow(img, u * 1.2);
            let (r, d) = (u * 0.26, u * 0.56);
            stroke_circle_aa(img, cx - d, cy + d, r, stroke, white);
            stroke_circle_aa(img, cx + d, cy - d, r, stroke, white);
            let off = r * std::f32::consts::FRAC_1_SQRT_2;
            draw_line_aa(
                img,
                cx - d + off,
                cy + d - off,
                cx + d - off,
                cy - d + off,
                stroke,
                white,
            );
            draw_sparkle(img, cx - u * 0.7, cy - u * 0.7, u * 0.16, a);
            draw_sparkle(img, cx + u * 0.7, cy + u * 0.7, u * 0.16, a);
        }
    }
}

fn draw_social_sticker_artwork(
    img: &mut RgbaImage,
    s: &SocialSticker,
    title: &str,
    subtitle: &str,
) {
    let w = img.width() as f32;
    let h = img.height() as f32;
    let k = w.min(h) / 512.0;
    let cx = w * 0.5;
    let r = 194.0 * k;
    let cy = h - 280.0 * k;
    let white = Color4::rgb(246, 244, 255);

    fill_radial_disc(img, cx, cy, r, s.inner, s.outer);
    stroke_circle_aa(img, cx, cy, r - 3.0 * k, 3.0 * k, s.accent.with_alpha(0.85));
    stroke_circle_aa(img, cx, cy, r - 13.0 * k, 1.2 * k, s.accent.with_alpha(0.3));

    // Deterministic per-sticker starfield.
    let mut seed =
        s.id.bytes()
            .fold(2166136261u32, |h, b| (h ^ b as u32).wrapping_mul(16777619));
    let mut rnd = || {
        seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
        (seed >> 8) as f32 / 16777216.0
    };
    for _ in 0..22 {
        let (ang, rad) = (
            rnd() * std::f32::consts::TAU,
            (0.25 + 0.65 * rnd().sqrt()) * r,
        );
        let (sz, alpha) = (0.8 + rnd() * 1.6, 0.3 + rnd() * 0.6);
        fill_circle_aa(
            img,
            cx + rad * ang.cos(),
            cy + rad * ang.sin(),
            sz * k,
            white.with_alpha(alpha),
        );
    }

    draw_social_icon(img, s, cx, cy - 8.0 * k, r * 0.5);

    let pill_w = w * 0.86;
    let pill_h = 80.0 * k;
    let pill_x = cx - pill_w * 0.5;
    let pill_y = h - pill_h - 18.0 * k;
    fill_rounded_rect_aa(img, pill_x, pill_y, pill_w, pill_h, 24.0 * k, s.outer);
    stroke_rounded_rect_aa(
        img,
        pill_x,
        pill_y,
        pill_w,
        pill_h,
        24.0 * k,
        2.4 * k,
        s.accent,
    );
    let inner_w = pill_w - 36.0 * k;
    draw_text_fit(img, title, cx, pill_y + 13.0 * k, 26.0 * k, inner_w, white);
    draw_text_fit(
        img,
        subtitle,
        cx,
        pill_y + 50.0 * k,
        13.0 * k,
        inner_w,
        s.accent,
    );
}

fn build_accessible_alt_text(
    template: &str,
    analysis: &FullChartAnalysis,
    has_location: bool,
    dt_label: &str,
) -> String {
    let sun_desc = analysis
        .planets
        .iter()
        .find(|p| p.id == 0)
        .map(|p| {
            format!(
                "Sun in {} {} degrees {} minutes",
                sign_full_name(p.sign_index),
                p.deg,
                p.min
            )
        })
        .unwrap_or_else(|| "Sun position available".to_string());
    let moon_desc = analysis
        .planets
        .iter()
        .find(|p| p.id == 1)
        .map(|p| {
            format!(
                "Moon in {} {} degrees {} minutes",
                sign_full_name(p.sign_index),
                p.deg,
                p.min
            )
        })
        .unwrap_or_else(|| "Moon position available".to_string());
    let asc_desc = if has_location && analysis.cusps.len() >= 13 {
        let si = ((analysis.asc / 30.0).floor() as u8) % 12;
        let deg = (analysis.asc % 30.0).floor() as u8;
        format!(", Ascendant in {} {} degrees", sign_full_name(si), deg)
    } else {
        ", houseless sky dial".to_string()
    };

    format!(
        "PARABOLA {} astrology sticker for {dt_label}. {sun_desc}, {moon_desc}{asc_desc}.",
        template.replace('_', " ")
    )
}

pub fn encode_png(img: &RgbaImage) -> Result<Vec<u8>, String> {
    let mut bytes = Vec::new();
    let mut cursor = Cursor::new(&mut bytes);
    img.write_to(&mut cursor, ImageFormat::Png)
        .map_err(|e| format!("PNG encode failed: {e}"))?;
    Ok(bytes)
}

pub fn render_astro_sticker(req: &RenderStickerRequest) -> Result<RichAstroMessagePayload, String> {
    if !req.jd_ut.is_finite() || !req.lat.is_finite() || !req.lon.is_finite() {
        return Err("RenderStickerRequest coordinates and JD must be finite".to_string());
    }

    let w = req
        .width
        .unwrap_or(DEFAULT_STICKER_DIM)
        .clamp(MIN_DIM, MAX_DIM);
    let h = req
        .height
        .unwrap_or(DEFAULT_STICKER_DIM)
        .clamp(MIN_DIM, MAX_DIM);

    let analysis_lat = if req.has_location { req.lat } else { 0.0 };
    let analysis_lon = if req.has_location { req.lon } else { 0.0 };
    let analysis = compute_full_chart_analysis_with_sidereal(
        req.jd_ut,
        analysis_lat,
        analysis_lon,
        &req.hsys,
        req.sidereal_ayanamsa,
        req.sidereal_config.as_ref(),
        &[],
    )?;

    let sec_analysis = match req.secondary_jd_ut {
        Some(s_jd) if s_jd.is_finite() => compute_full_chart_analysis_with_sidereal(
            s_jd,
            analysis_lat,
            analysis_lon,
            &req.hsys,
            req.sidereal_ayanamsa,
            req.sidereal_config.as_ref(),
            &[],
        )
        .ok(),
        _ => None,
    };

    let dt_label = format_deep_time_jd(req.jd_ut).display_utc;
    let short_dt = dt_label
        .split_whitespace()
        .take(2)
        .collect::<Vec<_>>()
        .join(" ");
    let tmpl = req.template.trim().to_ascii_lowercase();

    let social = social_sticker(&tmpl)
        .map(|s| customize_social(s, req))
        .transpose()?;
    let social = social.as_ref();
    // Social stickers keep their own banner: the chart title would break the joke.
    let social_live = social.map(|s| social_live_tagline(s, &analysis));
    let (title, subtitle) = if let (Some(s), Some((tag, _))) = (social, &social_live) {
        let pick = |o: &Option<String>, d: &str| {
            o.as_deref()
                .map(str::trim)
                .filter(|t| !t.is_empty())
                .unwrap_or(d)
                .to_string()
        };
        (pick(&req.banner, s.banner), pick(&req.tagline, tag))
    } else {
        match tmpl.as_str() {
            "big_three_badge" => (
                req.title.clone().unwrap_or_else(|| "BIG THREE".to_string()),
                req.subtitle.clone().unwrap_or_else(|| short_dt.clone()),
            ),
            "moon_phase" => {
                let sun_lon = analysis
                    .planets
                    .iter()
                    .find(|p| p.id == 0)
                    .map(|p| p.lon)
                    .unwrap_or(0.0);
                let moon_lon = analysis
                    .planets
                    .iter()
                    .find(|p| p.id == 1)
                    .map(|p| p.lon)
                    .unwrap_or(180.0);
                let (_, _, phase_name) = lunar_phase_summary(sun_lon, moon_lon);
                (
                    req.title
                        .clone()
                        .unwrap_or_else(|| phase_name.to_uppercase()),
                    req.subtitle.clone().unwrap_or_else(|| short_dt.clone()),
                )
            }
            "transit_alert" => (
                req.title
                    .clone()
                    .unwrap_or_else(|| "TRANSIT ALERT".to_string()),
                req.subtitle.clone().unwrap_or_else(|| short_dt.clone()),
            ),
            "synastry_spark" => (
                req.title
                    .clone()
                    .unwrap_or_else(|| "SYNASTRY SPARK".to_string()),
                req.subtitle.clone().unwrap_or_else(|| short_dt.clone()),
            ),
            _ => (
                req.title
                    .clone()
                    .unwrap_or_else(|| "PARABOLA CHART".to_string()),
                req.subtitle.clone().unwrap_or_else(|| short_dt.clone()),
            ),
        }
    };

    let mut canvas = RgbaImage::from_pixel(w, h, Rgba([0, 0, 0, 0]));
    match (social, tmpl.as_str()) {
        (Some(s), _) => draw_social_sticker_artwork(&mut canvas, s, &title, &subtitle),
        (_, "big_three_badge") => {
            draw_big_three_badge_artwork(&mut canvas, &analysis, req.has_location, &title)
        }
        (_, "moon_phase") => draw_moon_phase_artwork(&mut canvas, &analysis, &title),
        (_, "transit_alert") => {
            draw_transit_alert_artwork(&mut canvas, &analysis, &title, &subtitle)
        }
        _ => draw_natal_wheel_artwork(
            &mut canvas,
            &analysis,
            sec_analysis.as_ref(),
            req.has_location,
            &title,
            &subtitle,
        ),
    }

    let final_img = if req.transparent_die_cut {
        apply_die_cut_halo(&canvas, 5, Color4::rgba(242, 245, 255, 245))
    } else {
        canvas
    };

    let png_bytes = encode_png(&final_img)?;
    let blake3_hex = blake3::hash(&png_bytes).to_hex().to_string();
    let png_base64 = encode_base64_standard(&png_bytes);

    let saved_path = if let Some(ref out) = req.output_path {
        let p = PathBuf::from(out);
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        fs::write(&p, &png_bytes).map_err(|e| format!("Failed writing sticker '{out}': {e}"))?;
        Some(p.to_string_lossy().to_string())
    } else {
        None
    };

    let deep_link_uri = format!(
        "parabola://v1/sticker?template={}&jd={:.6}&hasLocation={}&lat={:.4}&lon={:.4}",
        tmpl, req.jd_ut, req.has_location, analysis_lat, analysis_lon,
    );
    let alt_text = match (social, &social_live) {
        (Some(s), Some((_, live))) => format!("{title} sticker: {}. {subtitle}.{live}", s.art_alt),
        _ => build_accessible_alt_text(&tmpl, &analysis, req.has_location, &dt_label),
    };

    let mut imessage_query_items = BTreeMap::new();
    imessage_query_items.insert("template".to_string(), tmpl.clone());
    imessage_query_items.insert("jd".to_string(), format!("{:.6}", req.jd_ut));
    imessage_query_items.insert("hasLocation".to_string(), req.has_location.to_string());
    imessage_query_items.insert("lat".to_string(), format!("{:.4}", analysis_lat));
    imessage_query_items.insert("lon".to_string(), format!("{:.4}", analysis_lon));
    imessage_query_items.insert("title".to_string(), title.clone());

    let mut android_share_extras = BTreeMap::new();
    android_share_extras.insert("android.intent.extra.SUBJECT".to_string(), title.clone());
    android_share_extras.insert(
        "android.intent.extra.TEXT".to_string(),
        format!("{alt_text}\n{deep_link_uri}"),
    );
    android_share_extras.insert("mimeType".to_string(), "image/png".to_string());

    Ok(RichAstroMessagePayload {
        template: tmpl,
        title,
        subtitle,
        alt_text,
        deep_link_uri,
        imessage_query_items,
        android_share_extras,
        width: w,
        height: h,
        transparent_die_cut: req.transparent_die_cut,
        png_base64,
        output_path: saved_path,
        blake3_hex,
    })
}

pub fn stage_sticker_pack(
    output_dir: &str,
    jd_ut: f64,
    has_location: bool,
    lat: f64,
    lon: f64,
    hsys: &str,
    title: Option<&str>,
    custom: &[RenderStickerRequest],
) -> Result<StickerPackManifest, String> {
    let dir = PathBuf::from(output_dir);
    fs::create_dir_all(&dir)
        .map_err(|e| format!("Failed creating sticker dir '{output_dir}': {e}"))?;

    let templates = list_sticker_templates();
    let mut items = Vec::with_capacity(templates.len());

    for t in &templates {
        let file_name = format!("{}.png", t.id);
        let file_path = dir.join(&file_name);
        let res = render_astro_sticker(&RenderStickerRequest {
            template: t.id.clone(),
            jd_ut,
            has_location,
            lat,
            lon,
            hsys: hsys.to_string(),
            title: title.map(|s| s.to_string()),
            transparent_die_cut: true,
            output_path: Some(file_path.to_string_lossy().to_string()),
            ..Default::default()
        })?;

        items.push(StickerPackItem {
            template: t.id.clone(),
            title: t.title.clone(),
            file_name,
            file_path: res.output_path.unwrap_or_default(),
            alt_text: res.alt_text,
            deep_link_uri: res.deep_link_uri,
            width: res.width,
            height: res.height,
            blake3_hex: res.blake3_hex,
        });
    }

    // Sticker Studio creations, after the built-in set.
    for (i, req) in custom.iter().enumerate() {
        let file_name = format!("custom_{i}.png");
        let file_path = dir.join(&file_name);
        let res = render_astro_sticker(&RenderStickerRequest {
            transparent_die_cut: true,
            output_path: Some(file_path.to_string_lossy().to_string()),
            width: None,
            height: None,
            ..req.clone()
        })?;
        items.push(StickerPackItem {
            template: res.template,
            title: res.title,
            file_name,
            file_path: res.output_path.unwrap_or_default(),
            alt_text: res.alt_text,
            deep_link_uri: res.deep_link_uri,
            width: res.width,
            height: res.height,
            blake3_hex: res.blake3_hex,
        });
    }

    // 96x96 tray icon for Gboard / iMessage MessagesExtension tray
    let tray_path = dir.join("tray_icon.png");
    let _ = render_astro_sticker(&RenderStickerRequest {
        template: "moon_phase".to_string(),
        jd_ut,
        has_location,
        lat,
        lon,
        hsys: hsys.to_string(),
        title: Some("PARABOLA".to_string()),
        transparent_die_cut: false,
        width: Some(96),
        height: Some(96),
        output_path: Some(tray_path.to_string_lossy().to_string()),
        ..Default::default()
    })?;

    let manifest = StickerPackManifest {
        pack_id: "science.deptoftheunseen.parabola.stickers".to_string(),
        title: title.unwrap_or("PARABOLA Celestial Pack").to_string(),
        output_dir: dir.to_string_lossy().to_string(),
        tray_icon_path: tray_path.to_string_lossy().to_string(),
        manifest_path: dir.join("manifest.json").to_string_lossy().to_string(),
        items,
    };

    let manifest_json = serde_json::to_string_pretty(&manifest)
        .map_err(|e| format!("Failed serializing sticker manifest: {e}"))?;
    fs::write(&manifest.manifest_path, manifest_json)
        .map_err(|e| format!("Failed writing sticker manifest: {e}"))?;

    Ok(manifest)
}

/// Renders an HD `1280x720` dark-astronomy stage PNG of `CastStageState` for
/// direct Chromecast `CastV2Client` Default Media Receiver playback & `/stage_frame.png`.
pub fn render_cast_stage_png(
    state: &CastStageState,
    width: u32,
    height: u32,
) -> Result<Vec<u8>, String> {
    let w = width.clamp(320, 1920);
    let h = height.clamp(240, 1080);

    let analysis_lat = if state.has_location { state.lat } else { 0.0 };
    let analysis_lon = if state.has_location { state.lon } else { 0.0 };
    let analysis = compute_full_chart_analysis_with_sidereal(
        state.jd_ut,
        analysis_lat,
        analysis_lon,
        &state.hsys,
        state.sidereal_ayanamsa,
        state.sidereal_config.as_ref(),
        &[],
    )?;

    let mut img = RgbaImage::from_pixel(w, h, Rgba([8, 12, 22, 255]));
    let panel = Color4::rgb(16, 22, 38);
    let accent = Color4::rgb(0, 240, 255);
    let gold = Color4::rgb(245, 200, 91);
    let text = Color4::rgb(238, 244, 252);
    let muted = Color4::rgb(142, 155, 181);

    // Header strip
    fill_rounded_rect_aa(&mut img, 20.0, 16.0, w as f32 - 40.0, 70.0, 14.0, panel);
    draw_text_aa(
        &mut img,
        "PARABOLA WIDE STAGE",
        40.0,
        28.0,
        10.0,
        accent,
        false,
    );
    draw_text_aa(&mut img, &state.title, 40.0, 46.0, 20.0, text, false);
    draw_text_aa(
        &mut img,
        &format!("{} | JD {:.4}", state.subtitle, state.jd_ut),
        w as f32 - 40.0 - ((state.subtitle.len() as f32 + 16.0) * 8.0).min(420.0),
        42.0,
        12.0,
        gold,
        false,
    );

    // Left: natal wheel panel
    let mut wheel_box = RgbaImage::from_pixel(560, 560, Rgba([0, 0, 0, 0]));
    draw_natal_wheel_artwork(
        &mut wheel_box,
        &analysis,
        None,
        state.has_location,
        &state.view_mode.to_ascii_uppercase(),
        &analysis.zodiac_mode.to_ascii_uppercase(),
    );
    for y in 0..560 {
        for x in 0..560 {
            let p = wheel_box.get_pixel(x, y).0;
            if p[3] > 0 {
                blend_px(
                    &mut img,
                    48 + x as i32,
                    112 + y as i32,
                    Color4::rgba(p[0], p[1], p[2], p[3]),
                    1.0,
                );
            }
        }
    }

    // Right: planet ephemeris telemetry panel
    let rx = 640.0;
    let rw = (w as f32 - rx - 24.0).max(220.0);
    fill_rounded_rect_aa(&mut img, rx, 106.0, rw, h as f32 - 126.0, 18.0, panel);
    stroke_rounded_rect_aa(
        &mut img,
        rx,
        106.0,
        rw,
        h as f32 - 126.0,
        18.0,
        1.5,
        accent.with_alpha(0.35),
    );
    draw_text_aa(
        &mut img,
        "PLANETARY TELEMETRY",
        rx + 24.0,
        126.0,
        13.0,
        accent,
        false,
    );

    let mut py = 160.0;
    for p in analysis.planets.iter().take(11) {
        draw_planet_glyph_aa(&mut img, p.id, rx + 36.0, py + 8.0, 9.0, gold);
        draw_text_aa(
            &mut img,
            &p.name.to_uppercase(),
            rx + 60.0,
            py + 1.0,
            13.0,
            text,
            false,
        );
        let rx_tag = if p.is_retrograde { " RX" } else { "" };
        let line = format!(
            "{:02}D{:02}M {} H{}{}",
            p.deg,
            p.min,
            sign_abbr(p.sign_index),
            if state.has_location { p.house } else { 0 },
            rx_tag
        );
        draw_text_aa(&mut img, &line, rx + 220.0, py + 1.0, 12.5, muted, false);
        py += 40.0;
    }

    if !analysis.aspects.is_empty() && py + 32.0 < h as f32 - 20.0 {
        draw_text_aa(
            &mut img,
            &format!("{} ACTIVE ASPECTS", analysis.aspects.len()),
            rx + 24.0,
            py + 12.0,
            12.0,
            gold,
            false,
        );
    }

    encode_png(&img)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_transparent_die_cut_stickers_with_accessible_metadata() {
        let templates = list_sticker_templates();
        assert_eq!(templates.len(), 5 + SOCIAL_STICKERS.len());

        for t in templates {
            let out = render_astro_sticker(&RenderStickerRequest {
                template: t.id.clone(),
                jd_ut: 2451545.0,
                has_location: true,
                transparent_die_cut: true,
                ..Default::default()
            })
            .unwrap();
            assert_eq!(out.width, 512);
            assert_eq!(out.height, 512);
            assert!(out.deep_link_uri.starts_with("parabola://v1/sticker?"));
            assert!(!out.alt_text.is_empty());
            if social_sticker(&t.id).is_none() {
                assert!(out.alt_text.contains("Sun in"));
                assert!(out.alt_text.contains("Moon in"));
            }

            let raw = crate::codec::decode_base64_standard(&out.png_base64).unwrap();
            assert!(raw.starts_with(b"\x89PNG\r\n\x1a\n"));
            let decoded = image::load_from_memory(&raw).unwrap().to_rgba8();
            assert_eq!(decoded.width(), 512);
            assert_eq!(decoded.height(), 512);
            // Outer corners stay transparent for true die-cut messaging peel stickers
            assert_eq!(decoded.get_pixel(0, 0).0[3], 0);
            assert_eq!(decoded.get_pixel(511, 511).0[3], 0);
        }
    }

    #[test]
    fn studio_overrides_text_icon_and_accent() {
        let out = render_astro_sticker(&RenderStickerRequest {
            template: "mercury_retrograde".into(),
            jd_ut: 2460410.5,
            banner: Some("  ".into()),
            tagline: Some("SEND HELP".into()),
            icon: Some("glyph_mercury".into()),
            accent_argb: Some(0xFFFF66AA),
            ..Default::default()
        })
        .unwrap();
        assert_eq!(out.title, "MERCURY RX", "blank banner keeps the default");
        assert_eq!(out.subtitle, "SEND HELP");
        assert!(out.alt_text.contains("the Mercury glyph"), "{}", out.alt_text);
        assert!(out.alt_text.contains("retrograde in Aries"), "{}", out.alt_text);
        assert!(!list_sticker_templates().iter().any(|t| t.id == "custom"));
        for id in STICKER_ICON_IDS {
            assert!(parse_sticker_icon(id).is_some(), "{id}");
        }
        let bad = render_astro_sticker(&RenderStickerRequest {
            template: "custom".into(),
            icon: Some("unicorn".into()),
            ..Default::default()
        });
        assert!(bad.unwrap_err().contains("glyph_sun"));
    }

    #[test]
    fn mercury_retrograde_sticker_reads_the_live_sky() {
        // 2000-01-01: Mercury direct; 2024-04-10: Mercury retrograde in Aries.
        let direct = render_astro_sticker(&RenderStickerRequest {
            template: "mercury_retrograde".into(),
            jd_ut: 2451545.0,
            title: Some("chart title must not leak".into()),
            ..Default::default()
        })
        .unwrap();
        assert_eq!(direct.title, "MERCURY RX");
        assert_eq!(direct.subtitle, "MERCURY DIRECT • NO EXCUSES");
        assert!(direct.alt_text.contains("skull"), "{}", direct.alt_text);
        assert!(
            direct.alt_text.contains("Mercury is direct in"),
            "{}",
            direct.alt_text
        );

        let rx = render_astro_sticker(&RenderStickerRequest {
            template: "mercury_retrograde".into(),
            jd_ut: 2460410.5,
            ..Default::default()
        })
        .unwrap();
        assert_eq!(rx.subtitle, "RIP MY GROUP CHAT");
        assert!(
            rx.alt_text.contains("Mercury is retrograde in Aries"),
            "{}",
            rx.alt_text
        );
    }

    #[test]
    fn stages_sticker_pack_and_renders_hd_chromecast_stage_png() {
        let dir = std::env::temp_dir().join("parabola_sticker_pack_test");
        let _ = fs::remove_dir_all(&dir);
        let manifest = stage_sticker_pack(
            dir.to_str().unwrap(),
            2461041.5,
            true,
            51.4779,
            -0.0015,
            "P",
            Some("New Year Chart"),
            &[RenderStickerRequest {
                template: "custom".into(),
                banner: Some("NEW YEAR ENERGY".into()),
                icon: Some("glyph_jupiter".into()),
                accent_argb: Some(0xFF66E09A),
                ..Default::default()
            }],
        )
        .unwrap();
        assert_eq!(manifest.items.len(), 5 + SOCIAL_STICKERS.len() + 1);
        let custom = manifest.items.last().unwrap();
        assert_eq!(custom.title, "NEW YEAR ENERGY");
        assert!(custom.alt_text.contains("Jupiter glyph"), "{}", custom.alt_text);
        assert!(std::path::Path::new(&manifest.manifest_path).is_file());
        assert!(std::path::Path::new(&manifest.tray_icon_path).is_file());
        for item in &manifest.items {
            assert!(std::path::Path::new(&item.file_path).is_file());
        }
        let _ = fs::remove_dir_all(&dir);

        let png = render_cast_stage_png(&CastStageState::default(), 1280, 720).unwrap();
        assert!(png.starts_with(b"\x89PNG\r\n\x1a\n"));
        let decoded = image::load_from_memory(&png).unwrap();
        assert_eq!(decoded.width(), 1280);
        assert_eq!(decoded.height(), 720);
    }
}
