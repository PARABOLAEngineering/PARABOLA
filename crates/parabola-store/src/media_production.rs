//! Headless & offscreen video rendering pipeline for PARABOLA.
//!
//! Reuses PARABOLA's native Flutter UI painters (`ChartWheelPainter`,
//! `AcgGlobePainter`, `AcgWorldMapPainter`, vector overlays) under an
//! externally driven deterministic [`VirtualMediaClock`], backed by
//! [`EphemerisTimelineCache`] (precomputed DE441 / legacy ephemeris anchors)
//! and bounded zero-bloat streaming into `ffmpeg`.

use std::collections::HashMap;
use std::fs;
use std::io::{BufReader, Read, Write};
#[cfg(windows)]
use std::net::TcpListener;
#[cfg(unix)]
use std::os::unix::net::{UnixListener, UnixStream};

/// Transport to the Flutter render worker. The worker protocol runs over a
/// Unix domain socket on Linux/macOS and a localhost TCP socket on Windows
/// (the Dart VM exposes no Unix domain sockets there); both share the same
/// stream API so the rest of the pipeline builds everywhere.
#[cfg(unix)]
type WorkerStream = UnixStream;
#[cfg(not(unix))]
type WorkerStream = std::net::TcpStream;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc;
use std::sync::{LazyLock, Mutex};
use std::time::{Duration, Instant, SystemTime};

use rayon::prelude::*;
use serde::{Deserialize, Serialize};

use crate::analysis::{
    AcgMapData, AnalyzedAspect, AnalyzedPlanet, FullChartAnalysis, compute_acg_map_data,
    compute_full_chart_analysis_with_sidereal,
};
use crate::runtime::{ExecCtx, OperationType, Status};

// ─────────────────────────────────────────────────────────────────────────────
// 1. Deterministic Virtual Media Clock (§3)
// ─────────────────────────────────────────────────────────────────────────────

/// Rational frame rate (`num / den` frames per second).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FrameRate {
    pub num: u32,
    pub den: u32,
}

impl Default for FrameRate {
    fn default() -> Self {
        Self { num: 30, den: 1 }
    }
}

impl FrameRate {
    pub fn new(num: u32, den: u32) -> Result<Self, String> {
        if num == 0 || den == 0 {
            return Err(format!(
                "Invalid frame rate {num}/{den}; num and den must be > 0"
            ));
        }
        Ok(Self { num, den })
    }

    pub fn fps_f64(self) -> f64 {
        self.num as f64 / self.den.max(1) as f64
    }
}

/// Exact presentation timestamp in nanoseconds independent of wall-clock render time.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, Default,
)]
#[serde(rename_all = "camelCase")]
pub struct MediaTime {
    pub ticks_ns: i128,
}

impl MediaTime {
    pub const ZERO: Self = Self { ticks_ns: 0 };

    pub fn from_seconds(secs: f64) -> Self {
        Self {
            ticks_ns: (secs * 1_000_000_000.0).round() as i128,
        }
    }

    /// Exact integer rational mapping `frame_index * den / num` seconds -> nanoseconds.
    pub fn from_frame(frame_index: u64, fps: FrameRate) -> Self {
        let num = fps.num.max(1) as i128;
        let den = fps.den.max(1) as i128;
        let ticks_ns = (frame_index as i128)
            .saturating_mul(1_000_000_000)
            .saturating_mul(den)
            / num;
        Self { ticks_ns }
    }

    pub fn as_secs_f64(self) -> f64 {
        self.ticks_ns as f64 / 1_000_000_000.0
    }

    pub fn as_micros_i64(self) -> i64 {
        (self.ticks_ns / 1_000) as i64
    }
}

/// Authoritative presentation-clock interface.
pub trait MediaClock {
    fn now(&self) -> MediaTime;
    fn frame_index(&self) -> u64;
    fn frame_rate(&self) -> FrameRate;
}

/// Deterministic production clock supporting arbitrary seeking, frame stepping,
/// pause/resume, frame-rate changes, and repeatable timestamp replay.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VirtualMediaClock {
    frame_idx: u64,
    fps: FrameRate,
    time_ns: i128,
    paused: bool,
}

impl Default for VirtualMediaClock {
    fn default() -> Self {
        Self::new(FrameRate::default())
    }
}

impl VirtualMediaClock {
    pub fn new(fps: FrameRate) -> Self {
        Self {
            frame_idx: 0,
            fps,
            time_ns: 0,
            paused: false,
        }
    }

    pub fn is_paused(&self) -> bool {
        self.paused
    }

    pub fn pause(&mut self) {
        self.paused = true;
    }

    pub fn resume(&mut self) {
        self.paused = false;
    }

    pub fn seek_frame(&mut self, frame_index: u64) {
        self.frame_idx = frame_index;
        self.time_ns = MediaTime::from_frame(frame_index, self.fps).ticks_ns;
    }

    pub fn seek_time(&mut self, ts: MediaTime) {
        let cl = ts.ticks_ns.max(0);
        self.time_ns = cl;
        let num = self.fps.num.max(1) as i128;
        let den = self.fps.den.max(1) as i128;
        let denom = 1_000_000_000i128 * den;
        self.frame_idx = ((cl.saturating_mul(num) + denom / 2) / denom) as u64;
    }

    pub fn step_frames(&mut self, delta: i64) {
        let next = if delta >= 0 {
            self.frame_idx.saturating_add(delta as u64)
        } else {
            self.frame_idx.saturating_sub(delta.unsigned_abs())
        };
        self.seek_frame(next);
    }

    /// Advances by one frame if not paused; returns the timestamp of the frame just emitted.
    pub fn tick_frame(&mut self) -> MediaTime {
        let current = self.now();
        if !self.paused {
            self.seek_frame(self.frame_idx.saturating_add(1));
        }
        current
    }

    /// Changes frame rate while keeping `now()` aligned to the current presentation instant.
    pub fn set_frame_rate(&mut self, fps: FrameRate) {
        let cur = self.now();
        self.fps = fps;
        self.seek_time(cur);
    }

    pub fn reset(&mut self) {
        self.frame_idx = 0;
        self.time_ns = 0;
        self.paused = false;
    }
}

impl MediaClock for VirtualMediaClock {
    fn now(&self) -> MediaTime {
        MediaTime {
            ticks_ns: self.time_ns,
        }
    }

    fn frame_index(&self) -> u64 {
        self.frame_idx
    }

    fn frame_rate(&self) -> FrameRate {
        self.fps
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// 2. Typed Production Config, Overlays & Reports
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum MediaSceneKind {
    #[default]
    StandardChart,
    AnimatedChart,
    OverlaysDemo,
    AcgGlobe,
    CombinedScene,
    TransparencyAlpha,
}

impl MediaSceneKind {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "a" | "standard" | "standard_chart" | "standardchart" | "chart" => {
                Ok(Self::StandardChart)
            }
            "b" | "animated" | "animated_chart" | "animatedchart" => Ok(Self::AnimatedChart),
            "c" | "overlay" | "overlays" | "overlays_demo" | "overlaysdemo" => {
                Ok(Self::OverlaysDemo)
            }
            "d" | "acg" | "globe" | "acg_globe" | "acgglobe" => Ok(Self::AcgGlobe),
            "e" | "combined" | "combined_scene" | "combinedscene" => Ok(Self::CombinedScene),
            "f" | "alpha" | "transparent" | "transparency" | "transparency_alpha" => {
                Ok(Self::TransparencyAlpha)
            }
            other => Err(format!(
                "Unknown media scene '{other}'. Expected standard_chart|animated_chart|overlays|acg_globe|combined|transparent (or a..f)"
            )),
        }
    }

    pub fn code(self) -> &'static str {
        match self {
            Self::StandardChart => "TestA_StandardChart",
            Self::AnimatedChart => "TestB_AnimatedChart",
            Self::OverlaysDemo => "TestC_OverlaysDemo",
            Self::AcgGlobe => "TestD_AcgGlobe",
            Self::CombinedScene => "TestE_CombinedScene",
            Self::TransparencyAlpha => "TestF_TransparencyAlpha",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum RenderSurfaceMode {
    #[default]
    InvisibleWindow,
    HeadlessOffscreen,
    VisibleWindow,
}

impl RenderSurfaceMode {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "invisible" | "invisible_window" | "invisiblewindow" | "hidden" => {
                Ok(Self::InvisibleWindow)
            }
            "offscreen" | "headless" | "headless_offscreen" | "headlessoffscreen" | "tester" => {
                Ok(Self::HeadlessOffscreen)
            }
            "visible" | "visible_window" | "visiblewindow" | "window" => Ok(Self::VisibleWindow),
            other => Err(format!(
                "Unknown render surface mode '{other}'. Expected invisible|offscreen|visible"
            )),
        }
    }

    fn env_value(self) -> &'static str {
        match self {
            Self::InvisibleWindow => "invisible",
            Self::HeadlessOffscreen => "offscreen",
            Self::VisibleWindow => "visible",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum MediaCaptureMethod {
    #[default]
    SceneSync,
    RepaintBoundaryAsync,
    WindowVsyncScheduled,
}

impl MediaCaptureMethod {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "scene_sync" | "scenesync" | "sync" => Ok(Self::SceneSync),
            "repaint_boundary" | "repaintboundary" | "repaint_boundary_async" | "async" => {
                Ok(Self::RepaintBoundaryAsync)
            }
            "vsync" | "window_vsync" | "window_vsync_scheduled" => Ok(Self::WindowVsyncScheduled),
            other => Err(format!(
                "Unknown capture method '{other}'. Expected scene_sync|repaint_boundary|vsync"
            )),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum MediaThemePreset {
    #[default]
    Obsidian,
    HelioGold,
    TransparentStage,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum OverlayAnimationKind {
    Fade,
    #[default]
    SlideUp,
    ScalePop,
}

/// What an overlay is. A `Tooltip` pins itself to a body on the wheel and, unless
/// it carries its own `text`, shows that body's live `fields` (resolved per frame
/// by the renderer, so a time-lapse keeps it true).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum OverlayKind {
    #[default]
    Card,
    Caption,
    Title,
    Tooltip,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaOverlaySpec {
    pub id: String,
    pub text: String,
    #[serde(default)]
    pub subtitle: String,
    #[serde(default = "default_overlay_x")]
    pub x_norm: f64,
    #[serde(default = "default_overlay_y")]
    pub y_norm: f64,
    #[serde(default = "default_overlay_w")]
    pub width_norm: f64,
    #[serde(default = "default_overlay_font_size")]
    pub font_size: f64,
    #[serde(default = "default_overlay_font_weight")]
    pub font_weight: i32,
    #[serde(default = "default_text_argb")]
    pub text_color_argb: i64,
    #[serde(default = "default_bg_argb")]
    pub bg_color_argb: i64,
    #[serde(default = "default_border_argb")]
    pub border_color_argb: i64,
    #[serde(default = "default_one")]
    pub opacity: f64,
    #[serde(default = "default_z")]
    pub z_index: i32,
    #[serde(default)]
    pub start_sec: f64,
    #[serde(default = "default_end_sec")]
    pub end_sec: f64,
    #[serde(default = "default_anim_sec")]
    pub entry_duration_sec: f64,
    #[serde(default = "default_anim_sec")]
    pub exit_duration_sec: f64,
    #[serde(default)]
    pub animation: OverlayAnimationKind,
    #[serde(default)]
    pub kind: OverlayKind,
    /// Body the tooltip points at ("Mars", "Sun", ...).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub anchor: Option<String>,
    /// Second body: the tooltip is about the aspect between `anchor` and this.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub anchor_b: Option<String>,
    /// Live facts to show when `text` is empty: name, sign, degree, house, rx, speed, aspect, orb.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub fields: Vec<String>,
}

fn default_overlay_x() -> f64 {
    0.05
}
fn default_overlay_y() -> f64 {
    0.78
}
fn default_overlay_w() -> f64 {
    0.42
}
fn default_overlay_font_size() -> f64 {
    18.0
}
fn default_overlay_font_weight() -> i32 {
    700
}
fn default_text_argb() -> i64 {
    0xFFEDF2FA
}
fn default_bg_argb() -> i64 {
    0xD90F1623
}
fn default_border_argb() -> i64 {
    0x997CE0F4
}
fn default_one() -> f64 {
    1.0
}
fn default_z() -> i32 {
    1
}
fn default_end_sec() -> f64 {
    60.0
}
fn default_anim_sec() -> f64 {
    0.35
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum VideoOutputFormat {
    #[default]
    Mp4H264,
    #[serde(alias = "movAlphaPng")]
    MovAlphaQtrle,
    WebmAlphaVp9,
}

impl VideoOutputFormat {
    pub fn infer_from_path(path: &str, transparent: bool) -> Self {
        let lower = path.to_ascii_lowercase();
        if lower.ends_with(".webm") {
            Self::WebmAlphaVp9
        } else if lower.ends_with(".mov") || (transparent && !lower.ends_with(".mp4")) {
            Self::MovAlphaQtrle
        } else {
            Self::Mp4H264
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum AudioTrackSpec {
    #[default]
    None,
    SineTone {
        frequency_hz: f64,
    },
    File {
        path: String,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaProductionSpec {
    pub scene: MediaSceneKind,
    pub output_path: String,
    #[serde(default = "default_w")]
    pub width: u32,
    #[serde(default = "default_h")]
    pub height: u32,
    #[serde(default)]
    pub fps: FrameRate,
    #[serde(default = "default_duration_sec")]
    pub duration_sec: f64,
    #[serde(default = "default_j2000")]
    pub jd_start_ut: f64,
    #[serde(default = "default_span_days")]
    pub jd_span_days: f64,
    #[serde(default = "default_lat")]
    pub lat: f64,
    #[serde(default = "default_lon")]
    pub lon: f64,
    #[serde(default = "default_hsys")]
    pub hsys: String,
    #[serde(default)]
    pub surface: RenderSurfaceMode,
    #[serde(default)]
    pub capture_method: MediaCaptureMethod,
    #[serde(default)]
    pub theme: MediaThemePreset,
    #[serde(default)]
    pub transparent_background: bool,
    #[serde(default)]
    pub output_format: Option<VideoOutputFormat>,
    #[serde(default)]
    pub audio: AudioTrackSpec,
    #[serde(default)]
    pub overlays: Vec<MediaOverlaySpec>,
    #[serde(default)]
    pub encode_video: bool,
    /// Scripted productions own highlights and theme: no demo auto-cycling.
    #[serde(default)]
    pub script_driven: bool,
    /// `[seconds, sky_progress]` keyframes, piecewise-linear and ascending: lets the
    /// sky hold still, then time-lapse, then hold. Empty = sky moves evenly.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub time_warp: Vec<[f64; 2]>,
}

fn default_w() -> u32 {
    1280
}
fn default_h() -> u32 {
    720
}
fn default_duration_sec() -> f64 {
    2.0
}
fn default_j2000() -> f64 {
    2451545.0
}
fn default_span_days() -> f64 {
    14.0
}
fn default_lat() -> f64 {
    40.7128
}
fn default_lon() -> f64 {
    -74.0060
}
fn default_hsys() -> String {
    "W".to_string()
}

impl Default for MediaProductionSpec {
    fn default() -> Self {
        Self {
            scene: MediaSceneKind::StandardChart,
            output_path: "/tmp/parabola_media_out.mp4".to_string(),
            width: 1280,
            height: 720,
            fps: FrameRate::default(),
            duration_sec: 2.0,
            jd_start_ut: 2451545.0,
            jd_span_days: 14.0,
            lat: 40.7128,
            lon: -74.0060,
            hsys: "W".to_string(),
            surface: RenderSurfaceMode::InvisibleWindow,
            capture_method: MediaCaptureMethod::SceneSync,
            theme: MediaThemePreset::Obsidian,
            transparent_background: false,
            output_format: None,
            audio: AudioTrackSpec::None,
            overlays: Vec::new(),
            encode_video: true,
            script_driven: false,
            time_warp: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MinimalFfmpegProfile {
    pub resolved_binary: String,
    pub zero_libav_rust_linkage: bool,
    pub pure_rust_wav_audio: bool,
    pub primary_alpha_codec: String,
    pub required_demuxers: Vec<String>,
    pub required_muxers: Vec<String>,
    pub required_encoders: Vec<String>,
    pub required_filters: Vec<String>,
    pub omitted_subsystems: Vec<String>,
    pub build_script_path: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaCapabilitiesReport {
    pub ffmpeg_path: Option<String>,
    pub ffmpeg_version: Option<String>,
    pub ffmpeg_binary_bytes: Option<u64>,
    pub ffprobe_path: Option<String>,
    pub flutter_bin: Option<String>,
    pub flutter_tester_path: Option<String>,
    pub dartaotruntime_path: Option<String>,
    pub frontend_server_snapshot: Option<String>,
    pub release_bundle_path: String,
    pub release_bundle_exists: bool,
    pub display_env: Option<String>,
    pub wayland_display_env: Option<String>,
    pub xdg_session_type: Option<String>,
    pub invisible_window_supported: bool,
    pub headless_offscreen_supported: bool,
    pub gpu_busy_sysfs_paths: Vec<String>,
    pub alpha_encoders_available: Vec<String>,
    pub minimal_ffmpeg_profile: MinimalFfmpegProfile,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaBenchmarkMetrics {
    pub label: String,
    pub scene: MediaSceneKind,
    pub surface: RenderSurfaceMode,
    pub capture_method: MediaCaptureMethod,
    pub width: u32,
    pub height: u32,
    pub fps: FrameRate,
    pub frames_rendered: u64,
    pub intended_duration_sec: f64,
    pub total_render_ms: f64,
    pub render_fps: f64,
    pub production_speed_x: f64,
    pub avg_frame_ms: f64,
    pub p50_frame_ms: f64,
    pub p95_frame_ms: f64,
    pub p99_frame_ms: f64,
    pub avg_layout_paint_ms: f64,
    pub avg_raster_ms: f64,
    pub avg_readback_ms: f64,
    pub ephemeris_compute_ms: f64,
    pub encode_time_ms: f64,
    pub cpu_utilization_pct: f64,
    pub gpu_utilization_pct: Option<f64>,
    pub peak_memory_mb: f64,
    pub frame_drops: u64,
    pub sync_stalls: u64,
    pub vsync_stalls: u64,
    pub output_bytes: Option<u64>,
    pub alpha_verified: Option<AlphaInspectionSummary>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlphaInspectionSummary {
    pub has_fully_transparent_pixels: bool,
    pub has_translucent_pixels: bool,
    pub has_opaque_pixels: bool,
    pub corner_alpha: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaProductionResult {
    pub output_path: String,
    pub output_format: VideoOutputFormat,
    pub metrics: MediaBenchmarkMetrics,
    pub first_frame_hash: String,
    pub last_frame_hash: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaBenchmarkOptions {
    #[serde(default = "default_bench_tests")]
    pub tests: Vec<MediaSceneKind>,
    #[serde(default = "default_bench_resolutions")]
    pub resolutions: Vec<(u32, u32)>,
    #[serde(default = "default_bench_fps")]
    pub fps_list: Vec<u32>,
    #[serde(default = "default_bench_surfaces")]
    pub surfaces: Vec<RenderSurfaceMode>,
    #[serde(default = "default_bench_captures")]
    pub capture_methods: Vec<MediaCaptureMethod>,
    #[serde(default = "default_bench_frames")]
    pub frames_per_run: u64,
    #[serde(default)]
    pub encode_video: bool,
}

fn default_bench_tests() -> Vec<MediaSceneKind> {
    vec![
        MediaSceneKind::StandardChart,
        MediaSceneKind::AnimatedChart,
        MediaSceneKind::OverlaysDemo,
        MediaSceneKind::AcgGlobe,
        MediaSceneKind::CombinedScene,
        MediaSceneKind::TransparencyAlpha,
    ]
}
fn default_bench_resolutions() -> Vec<(u32, u32)> {
    vec![(1280, 720), (1920, 1080)]
}
fn default_bench_fps() -> Vec<u32> {
    vec![30, 60]
}
fn default_bench_surfaces() -> Vec<RenderSurfaceMode> {
    vec![
        RenderSurfaceMode::InvisibleWindow,
        RenderSurfaceMode::HeadlessOffscreen,
        RenderSurfaceMode::VisibleWindow,
    ]
}
fn default_bench_captures() -> Vec<MediaCaptureMethod> {
    vec![
        MediaCaptureMethod::SceneSync,
        MediaCaptureMethod::RepaintBoundaryAsync,
    ]
}
fn default_bench_frames() -> u64 {
    45
}

impl Default for MediaBenchmarkOptions {
    fn default() -> Self {
        Self {
            tests: default_bench_tests(),
            resolutions: default_bench_resolutions(),
            fps_list: default_bench_fps(),
            surfaces: default_bench_surfaces(),
            capture_methods: default_bench_captures(),
            frames_per_run: default_bench_frames(),
            encode_video: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaFeasibilitySuiteResult {
    pub capabilities: MediaCapabilitiesReport,
    pub vsync_probe_results: Vec<VsyncProbeEntry>,
    pub runs: Vec<MediaBenchmarkMetrics>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VsyncProbeEntry {
    pub surface: RenderSurfaceMode,
    pub frames_probed: u64,
    pub vsync_stalls: u64,
    pub avg_frame_ms: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaDeterminismSuiteResult {
    pub surface: RenderSurfaceMode,
    pub repeated_timestamp_exact_match: bool,
    pub repeated_timestamp_max_channel_diff: u8,
    pub forward_backward_seek_exact_match: bool,
    pub forward_backward_seek_max_channel_diff: u8,
    pub live_overlay_edit_changed_pixels: bool,
    pub live_overlay_edit_preserved_after_seek: bool,
    pub raw_alpha_preserved: bool,
    pub ffmpeg_alpha_roundtrip_verified: bool,
    pub forced_ffmpeg_failure_captured: bool,
    pub forced_ffmpeg_error: String,
    pub worker_loss_recovered: bool,
}

// Live preview session DTOs (§8)

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaSessionConfig {
    pub scene: MediaSceneKind,
    #[serde(default = "default_w")]
    pub width: u32,
    #[serde(default = "default_h")]
    pub height: u32,
    #[serde(default)]
    pub fps: FrameRate,
    #[serde(default = "default_duration_sec")]
    pub duration_sec: f64,
    #[serde(default = "default_j2000")]
    pub jd_start_ut: f64,
    #[serde(default = "default_span_days")]
    pub jd_span_days: f64,
    #[serde(default = "default_lat")]
    pub lat: f64,
    #[serde(default = "default_lon")]
    pub lon: f64,
    #[serde(default)]
    pub surface: RenderSurfaceMode,
    #[serde(default)]
    pub transparent_background: bool,
    #[serde(default)]
    pub overlays: Vec<MediaOverlaySpec>,
}

impl Default for MediaSessionConfig {
    fn default() -> Self {
        Self {
            scene: MediaSceneKind::OverlaysDemo,
            width: 1280,
            height: 720,
            fps: FrameRate::default(),
            duration_sec: 5.0,
            jd_start_ut: 2451545.0,
            jd_span_days: 14.0,
            lat: 40.7128,
            lon: -74.0060,
            surface: RenderSurfaceMode::InvisibleWindow,
            transparent_background: false,
            overlays: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct MediaScenePatch {
    pub scene: Option<MediaSceneKind>,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub theme: Option<MediaThemePreset>,
    pub transparent_background: Option<bool>,
    pub globe_lon_offset_deg: Option<f64>,
    pub globe_zoom_override: Option<f64>,
    pub acg2d_blend_override: Option<f64>,
    pub highlighted_planet_index: Option<usize>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaSessionSnapshot {
    pub session_id: String,
    pub clock_frame_index: u64,
    pub clock_time_sec: f64,
    pub fps: FrameRate,
    pub paused: bool,
    pub scene: MediaSceneKind,
    pub width: u32,
    pub height: u32,
    pub overlay_count: usize,
    pub ephemeris_compute_ms: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaFrameResult {
    pub session_id: String,
    pub frame_index: u64,
    pub timestamp_sec: f64,
    pub width: u32,
    pub height: u32,
    pub frame_hash: String,
    pub layout_paint_ms: f64,
    pub raster_ms: f64,
    pub readback_ms: f64,
    pub total_roundtrip_ms: f64,
    pub overlay_count: usize,
}

// ─────────────────────────────────────────────────────────────────────────────
// 3. Wire Payloads Shared with `flutter_ui/lib/media/production_models.dart`
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct WireSceneStaticData {
    scene_revision: u64,
    title: String,
    subtitle: String,
    lat: f64,
    lon: f64,
    has_location: bool,
    natal_cusps: Vec<f64>,
    natal_planets: Vec<AnalyzedPlanet>,
    acg_curves: serde_json::Value,
    acg_cities: serde_json::Value,
    acg_parans: serde_json::Value,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct WireFrameCommand<'a> {
    frame_index: u64,
    timestamp_us: i64,
    fps_num: u32,
    fps_den: u32,
    width: u32,
    height: u32,
    scene_kind: MediaSceneKind,
    theme_preset: MediaThemePreset,
    transparent_background: bool,
    capture_method: MediaCaptureMethod,
    jd_ut: f64,
    planets: &'a [AnalyzedPlanet],
    outer_planets: &'a [AnalyzedPlanet],
    aspects: &'a [AnalyzedAspect],
    lots: &'a [crate::analysis::AnalyzedLot],
    cusps: &'a [f64],
    highlighted_planet_index: Option<usize>,
    hovered_planet: Option<&'a str>,
    hovered_angle: Option<&'a str>,
    highlighted_paran_index: Option<usize>,
    selected_city_index: Option<usize>,
    globe_lon_deg: f64,
    globe_lat_deg: f64,
    globe_zoom: f64,
    acg2d_blend: f64,
    transition_progress: f64,
    overlays: &'a [MediaOverlaySpec],
}

// ─────────────────────────────────────────────────────────────────────────────
// 4. Decoupled Ephemeris Timeline Cache (§6)
// ─────────────────────────────────────────────────────────────────────────────

/// Precomputed astronomical anchor timeline so the visual renderer never calls
/// legacy ephemeris C APIs inside the frame rendering loop.
#[derive(Debug, Clone)]
pub struct EphemerisTimelineCache {
    pub jd_start_ut: f64,
    pub jd_span_days: f64,
    pub anchors: Vec<FullChartAnalysis>,
    pub acg_map: AcgMapData,
    pub ephemeris_compute_ms: f64,
}

impl EphemerisTimelineCache {
    pub fn precompute(
        jd_start_ut: f64,
        jd_span_days: f64,
        lat: f64,
        lon: f64,
        hsys: &str,
        include_acg: bool,
    ) -> Result<Self, String> {
        let t0 = Instant::now();
        let anchor_count = if jd_span_days.abs() <= 1e-6 {
            1usize
        } else {
            ((jd_span_days.abs() * 2.0).ceil() as usize).clamp(2, 64)
        };

        let anchor_jds: Vec<f64> = (0..anchor_count)
            .map(|i| {
                if anchor_count <= 1 {
                    jd_start_ut
                } else {
                    jd_start_ut + jd_span_days * (i as f64 / (anchor_count - 1) as f64)
                }
            })
            .collect();

        let hsys_owned = hsys.to_string();
        let anchors_res: Vec<Result<FullChartAnalysis, String>> = anchor_jds
            .par_iter()
            .map(|&jd| {
                compute_full_chart_analysis_with_sidereal(
                    jd,
                    lat,
                    lon,
                    &hsys_owned,
                    None,
                    None,
                    &[],
                )
            })
            .collect();

        let mut anchors = Vec::with_capacity(anchors_res.len());
        for res in anchors_res {
            anchors.push(res?);
        }

        let acg_map = if include_acg {
            compute_acg_map_data(jd_start_ut, 5.0, &[])
        } else {
            AcgMapData {
                jd_ut: jd_start_ut,
                gst_deg: 0.0,
                max_orb_deg: 5.0,
                curves: Vec::new(),
                cities: Vec::new(),
                parans: Vec::new(),
            }
        };

        Ok(Self {
            jd_start_ut,
            jd_span_days,
            anchors,
            acg_map,
            ephemeris_compute_ms: t0.elapsed().as_secs_f64() * 1000.0,
        })
    }

    pub fn natal_anchor(&self) -> &FullChartAnalysis {
        &self.anchors[0]
    }

    /// Evaluates interpolated planetary positions at normalized timeline ratio `progress in [0, 1]`
    /// without invoking legacy ephemeris.
    pub fn evaluate_at_progress(
        &self,
        progress: f64,
    ) -> (f64, Vec<AnalyzedPlanet>, Vec<AnalyzedAspect>) {
        let p = progress.clamp(0.0, 1.0);
        let jd = self.jd_start_ut + self.jd_span_days * p;
        if self.anchors.len() <= 1 || p <= 0.0 {
            let a = &self.anchors[0];
            return (jd, a.planets.clone(), a.aspects.clone());
        }
        let max_idx = self.anchors.len() - 1;
        let scaled = p * max_idx as f64;
        let lo = (scaled.floor() as usize).min(max_idx - 1);
        let hi = lo + 1;
        let frac = (scaled - lo as f64).clamp(0.0, 1.0);

        let a = &self.anchors[lo];
        let b = &self.anchors[hi];
        let mut planets = Vec::with_capacity(a.planets.len());
        for (idx, pa) in a.planets.iter().enumerate() {
            let mut out = pa.clone();
            if let Some(pb) = b.planets.get(idx) {
                let mut diff = (pb.lon - pa.lon).rem_euclid(360.0);
                if diff > 180.0 {
                    diff -= 360.0;
                }
                let lon = (pa.lon + diff * frac).rem_euclid(360.0);
                out.lon = lon;
                out.speed_lon = pa.speed_lon + (pb.speed_lon - pa.speed_lon) * frac;
                out.is_retrograde = out.speed_lon < 0.0;
                let zp = crate::zodiac::ZodiacPosition::from_lon(lon);
                out.sign_index = zp.sign as u8;
                out.sign_name = format!("{:?}", zp.sign);
                out.deg = zp.degrees;
                out.min = zp.minutes;
                out.sec = zp.seconds;
            }
            planets.push(out);
        }

        let aspects = recompute_lightweight_aspects(&planets);
        (jd, planets, aspects)
    }

    fn to_wire_static_data(&self, scene_revision: u64, title: &str) -> WireSceneStaticData {
        let natal = self.natal_anchor();
        WireSceneStaticData {
            scene_revision,
            title: title.to_string(),
            subtitle: natal.utc_datetime.clone(),
            lat: natal.lat,
            lon: natal.lon,
            has_location: true,
            natal_cusps: natal.cusps.clone(),
            natal_planets: natal.planets.clone(),
            acg_curves: serde_json::to_value(&self.acg_map.curves).unwrap_or_default(),
            acg_cities: serde_json::to_value(&self.acg_map.cities).unwrap_or_default(),
            acg_parans: serde_json::to_value(&self.acg_map.parans).unwrap_or_default(),
        }
    }
}

fn recompute_lightweight_aspects(planets: &[AnalyzedPlanet]) -> Vec<AnalyzedAspect> {
    const DEFS: &[(&str, f64, f64)] = &[
        ("Conjunction", 0.0, 8.0),
        ("Opposition", 180.0, 8.0),
        ("Trine", 120.0, 6.0),
        ("Square", 90.0, 6.0),
        ("Sextile", 60.0, 4.0),
        ("Quincunx", 150.0, 3.0),
    ];
    let limit = planets.len().min(10);
    let mut out = Vec::new();
    for i in 0..limit {
        for j in (i + 1)..limit {
            let mut sep = (planets[i].lon - planets[j].lon).abs().rem_euclid(360.0);
            if sep > 180.0 {
                sep = 360.0 - sep;
            }
            for &(name, exact, max_orb) in DEFS {
                let orb = (sep - exact).abs();
                if orb <= max_orb {
                    out.push(AnalyzedAspect {
                        body_a: planets[i].name.clone(),
                        body_b: planets[j].name.clone(),
                        aspect_name: name.to_string(),
                        exact_angle: exact,
                        orb_deg: orb,
                        is_applying: false,
                    });
                    break;
                }
            }
        }
    }
    out
}

/// Deterministic ACG globe camera matching `evaluateDeterministicAcgCamera` in Dart.
fn deterministic_acg_camera(
    time_sec: f64,
    lon_offset: f64,
    zoom_override: Option<f64>,
) -> (f64, f64, f64) {
    let raw_lon = (-35.0 + lon_offset + time_sec * 18.0 + 180.0).rem_euclid(360.0) - 180.0;
    let lat_osc = (22.0 + 10.0 * (time_sec * 0.7).sin()).clamp(-80.0, 80.0);
    let zoom = zoom_override
        .unwrap_or_else(|| (1.05 + 0.18 * (0.5 - 0.5 * (time_sec * 0.9).cos())).clamp(0.75, 4.0));
    (raw_lon, lat_osc, zoom)
}

fn default_demo_overlays() -> Vec<MediaOverlaySpec> {
    vec![
        MediaOverlaySpec {
            id: "banner_main".to_string(),
            text: "PARABOLA LIVE TELEMETRY".to_string(),
            subtitle: "DE441 Precision • Deterministic Clock".to_string(),
            x_norm: 0.04,
            y_norm: 0.04,
            width_norm: 0.44,
            font_size: 16.0,
            font_weight: 800,
            text_color_argb: 0xFFEDF2FA,
            bg_color_argb: 0xCC0A101B,
            border_color_argb: 0xAA7CE0F4,
            opacity: 0.96,
            z_index: 2,
            start_sec: 0.0,
            end_sec: 60.0,
            entry_duration_sec: 0.25,
            exit_duration_sec: 0.25,
            animation: OverlayAnimationKind::SlideUp,
            kind: OverlayKind::Card,
            anchor: None,
            anchor_b: None,
            fields: Vec::new(),
        },
        MediaOverlaySpec {
            id: "callout_aspect".to_string(),
            text: "☉ SUN — ☽ MOON TRANSIT".to_string(),
            subtitle: "Orb-modulated Aspect & Zenith Arc".to_string(),
            x_norm: 0.54,
            y_norm: 0.76,
            width_norm: 0.42,
            font_size: 15.0,
            font_weight: 700,
            text_color_argb: 0xFFF3C969,
            bg_color_argb: 0xCC0F1623,
            border_color_argb: 0xAAF3C969,
            opacity: 0.95,
            z_index: 3,
            start_sec: 0.2,
            end_sec: 60.0,
            entry_duration_sec: 0.35,
            exit_duration_sec: 0.35,
            animation: OverlayAnimationKind::ScalePop,
            kind: OverlayKind::Card,
            anchor: None,
            anchor_b: None,
            fields: Vec::new(),
        },
        MediaOverlaySpec {
            id: "badge_layer".to_string(),
            text: "Z-INDEX LAYER 1 BACKDROP".to_string(),
            subtitle: "Timed Entry & Exit Window".to_string(),
            x_norm: 0.04,
            y_norm: 0.80,
            width_norm: 0.38,
            font_size: 13.0,
            font_weight: 500,
            text_color_argb: 0xFF7CE0F4,
            bg_color_argb: 0xB8172133,
            border_color_argb: 0x805E8BFF,
            opacity: 0.90,
            z_index: 1,
            start_sec: 0.4,
            end_sec: 59.0,
            entry_duration_sec: 0.30,
            exit_duration_sec: 0.30,
            animation: OverlayAnimationKind::Fade,
            kind: OverlayKind::Card,
            anchor: None,
            anchor_b: None,
            fields: Vec::new(),
        },
    ]
}

// ─────────────────────────────────────────────────────────────────────────────
// 5. Environment Discovery & Linux /proc Telemetry
// ─────────────────────────────────────────────────────────────────────────────

fn workspace_root() -> PathBuf {
    if let Ok(env_root) = std::env::var("PARABOLA_WORKSPACE_ROOT") {
        let p = PathBuf::from(env_root);
        if p.join("flutter_ui/pubspec.yaml").exists() {
            return p;
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        for cand in [cwd.as_path(), cwd.parent().unwrap_or(cwd.as_path())] {
            if cand.join("flutter_ui/pubspec.yaml").exists() {
                return cand.to_path_buf();
            }
        }
    }
    PathBuf::from(concat!(env!("CARGO_MANIFEST_DIR"), "/../.."))
}

fn find_in_path(bin: &str) -> Option<PathBuf> {
    let out = Command::new("which").arg(bin).output().ok()?;
    if !out.status.success() {
        return None;
    }
    let s = String::from_utf8_lossy(&out.stdout)
        .lines()
        .next()?
        .trim()
        .to_string();
    if s.is_empty() {
        None
    } else {
        Some(PathBuf::from(s))
    }
}

struct FlutterSdkPaths {
    flutter_bin: PathBuf,
    flutter_tester: PathBuf,
    dartaotruntime: PathBuf,
    frontend_server_snapshot: PathBuf,
    patched_sdk: PathBuf,
    icudtl_dat: PathBuf,
}

fn resolve_flutter_sdk_paths() -> Option<FlutterSdkPaths> {
    let flutter_bin = find_in_path("flutter")?;
    let resolved = fs::canonicalize(&flutter_bin).unwrap_or(flutter_bin.clone());
    // .../flutter/bin/flutter -> .../flutter
    let sdk_root = resolved.parent()?.parent()?.to_path_buf();

    #[cfg(target_os = "windows")]
    let (engine_dir, exe, tester_name, snapshot_name) = (
        "windows-x64",
        ".exe",
        "flutter_tester.exe",
        "frontend_server_aot.dart.snapshot",
    );
    #[cfg(not(target_os = "windows"))]
    let (engine_dir, exe, tester_name, snapshot_name) = (
        "linux-x64",
        "",
        "flutter_tester",
        "frontend_server_aot.dart.snapshot",
    );

    let engine_dir = sdk_root.join("bin/cache/artifacts/engine").join(engine_dir);
    let dart_bin = sdk_root.join("bin/cache/dart-sdk/bin");
    let flutter_tester = engine_dir.join(tester_name);
    let dartaotruntime = dart_bin.join(format!("dartaotruntime{exe}"));
    let frontend_server_snapshot = engine_dir.join(snapshot_name);
    let patched_sdk = sdk_root.join("bin/cache/artifacts/engine/common/flutter_patched_sdk");
    let icudtl_dat = engine_dir.join("icudtl.dat");

    if flutter_tester.exists()
        && dartaotruntime.exists()
        && frontend_server_snapshot.exists()
        && patched_sdk.exists()
    {
        Some(FlutterSdkPaths {
            flutter_bin,
            flutter_tester,
            dartaotruntime,
            frontend_server_snapshot,
            patched_sdk,
            icudtl_dat,
        })
    } else {
        None
    }
}

fn list_gpu_busy_sysfs() -> Vec<String> {
    let mut found = Vec::new();
    if let Ok(entries) = fs::read_dir("/sys/class/drm") {
        for e in entries.flatten() {
            let p = e.path().join("device/gpu_busy_percent");
            if p.exists() && fs::read_to_string(&p).is_ok() {
                found.push(p.to_string_lossy().to_string());
            }
        }
    }
    found.sort();
    found
}

fn sample_gpu_busy_pct(paths: &[String]) -> Option<f64> {
    let mut vals = Vec::new();
    for p in paths {
        if let Ok(s) = fs::read_to_string(p) {
            if let Ok(v) = s.trim().parse::<f64>() {
                vals.push(v);
            }
        }
    }
    if vals.is_empty() {
        None
    } else {
        Some(vals.iter().sum::<f64>() / vals.len() as f64)
    }
}

fn read_proc_cpu_ticks(pid: u32) -> u64 {
    let path = format!("/proc/{pid}/stat");
    let Ok(raw) = fs::read_to_string(path) else {
        return 0;
    };
    let Some(close_paren) = raw.rfind(')') else {
        return 0;
    };
    let rest = &raw[close_paren + 1..];
    let fields: Vec<&str> = rest.split_whitespace().collect();
    // After ')': field[0]=state(2), field[11]=utime(13), field[12]=stime(14)
    let utime = fields
        .get(11)
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(0);
    let stime = fields
        .get(12)
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(0);
    utime + stime
}

fn read_proc_peak_rss_mb(pid: u32) -> f64 {
    let path = format!("/proc/{pid}/status");
    let Ok(raw) = fs::read_to_string(path) else {
        return 0.0;
    };
    let mut best_kb = 0.0f64;
    for line in raw.lines() {
        if line.starts_with("VmHWM:") || line.starts_with("VmRSS:") {
            if let Some(kb_str) = line.split_whitespace().nth(1) {
                if let Ok(kb) = kb_str.parse::<f64>() {
                    best_kb = best_kb.max(kb);
                }
            }
        }
    }
    best_kb / 1024.0
}

pub fn resolve_ffmpeg_bin() -> String {
    if let Ok(custom) = std::env::var("PARABOLA_FFMPEG_BIN") {
        let trimmed = custom.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let sidecar = dir.join("ffmpeg-parabola");
            if sidecar.exists() {
                return sidecar.to_string_lossy().to_string();
            }
        }
    }
    "ffmpeg".to_string()
}

pub fn probe_media_capabilities() -> MediaCapabilitiesReport {
    let root = workspace_root();

    // The desktop release bundle (used by the `invisible`/`visible` surfaces)
    // lives at a per-OS path; Windows needs no X11/Wayland display.
    let release_bundle = release_bundle_path(&root.join("flutter_ui"));

    let configured_ffmpeg = resolve_ffmpeg_bin();
    let ffmpeg_path = if Path::new(&configured_ffmpeg).is_absolute()
        || configured_ffmpeg.contains(std::path::MAIN_SEPARATOR)
    {
        let p = PathBuf::from(&configured_ffmpeg);
        p.exists().then_some(p)
    } else {
        find_in_path(&configured_ffmpeg)
    };
    let ffmpeg_binary_bytes = ffmpeg_path
        .as_ref()
        .and_then(|p| fs::metadata(p).ok())
        .map(|m| m.len());
    let ffprobe_path = find_in_path("ffprobe");
    let sdk = resolve_flutter_sdk_paths();

    let ffmpeg_version = ffmpeg_path.as_ref().and_then(|p| {
        let out = Command::new(p).arg("-version").output().ok()?;
        let line = String::from_utf8_lossy(&out.stdout)
            .lines()
            .next()?
            .to_string();
        Some(line)
    });

    let alpha_encoders_available = ffmpeg_path
        .as_ref()
        .map(|p| {
            let out = Command::new(p)
                .args(["-hide_banner", "-encoders"])
                .output()
                .ok();
            let text = out
                .map(|o| String::from_utf8_lossy(&o.stdout).to_string())
                .unwrap_or_default();
            ["qtrle", "libx264", "aac", "png", "libvpx-vp9", "prores_ks"]
                .iter()
                .filter(|enc| text.contains(**enc))
                .map(|s| (*s).to_string())
                .collect()
        })
        .unwrap_or_default();

    let display_env = std::env::var("DISPLAY").ok().filter(|s| !s.is_empty());
    let wayland_display_env = std::env::var("WAYLAND_DISPLAY")
        .ok()
        .filter(|s| !s.is_empty());
    let xdg_session_type = std::env::var("XDG_SESSION_TYPE")
        .ok()
        .filter(|s| !s.is_empty());

    let release_bundle_exists = release_bundle.exists();
    // On Windows an invisible top-level window can be realised without any
    // display server; on Linux/macOS the InvisibleWindow surface needs a
    // compositor (X11/Wayland) to rasterise on the GPU.
    #[cfg(target_os = "windows")]
    let invisible_window_supported = release_bundle_exists;
    #[cfg(not(target_os = "windows"))]
    let invisible_window_supported =
        release_bundle_exists && (display_env.is_some() || wayland_display_env.is_some());
    let headless_offscreen_supported =
        sdk.is_some() && root.join("flutter_ui/build/flutter_assets").exists();

    let minimal_ffmpeg_profile = MinimalFfmpegProfile {
        resolved_binary: configured_ffmpeg,
        zero_libav_rust_linkage: true,
        pure_rust_wav_audio: true,
        primary_alpha_codec: "qtrle (QuickTime Animation RLE, argb)".to_string(),
        required_demuxers: vec!["rawvideo".into(), "wav".into(), "mov".into()],
        required_muxers: vec!["mp4".into(), "mov".into(), "rawvideo".into()],
        required_encoders: vec!["libx264".into(), "qtrle".into(), "aac".into()],
        required_filters: vec!["format".into(), "scale".into(), "aresample".into()],
        omitted_subsystems: vec![
            "libavdevice / lavfi synthetic sine generator".into(),
            "ffplay SDL player".into(),
            "libpostproc".into(),
            "network protocols & streaming muxers".into(),
            "legacy/unused codecs & hwaccel wrappers".into(),
        ],
        build_script_path: root
            .join("scripts/build_minimal_ffmpeg.sh")
            .to_string_lossy()
            .to_string(),
    };

    MediaCapabilitiesReport {
        ffmpeg_path: ffmpeg_path.map(|p| p.to_string_lossy().to_string()),
        ffmpeg_version,
        ffmpeg_binary_bytes,
        ffprobe_path: ffprobe_path.map(|p| p.to_string_lossy().to_string()),
        flutter_bin: sdk
            .as_ref()
            .map(|s| s.flutter_bin.to_string_lossy().to_string()),
        flutter_tester_path: sdk
            .as_ref()
            .map(|s| s.flutter_tester.to_string_lossy().to_string()),
        dartaotruntime_path: sdk
            .as_ref()
            .map(|s| s.dartaotruntime.to_string_lossy().to_string()),
        frontend_server_snapshot: sdk
            .as_ref()
            .map(|s| s.frontend_server_snapshot.to_string_lossy().to_string()),
        release_bundle_path: release_bundle.to_string_lossy().to_string(),
        release_bundle_exists,
        display_env,
        wayland_display_env,
        xdg_session_type,
        invisible_window_supported,
        headless_offscreen_supported,
        gpu_busy_sysfs_paths: list_gpu_busy_sysfs(),
        alpha_encoders_available,
        minimal_ffmpeg_profile,
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// 6. Flutter Render Worker Process & Socket Pipe
// ─────────────────────────────────────────────────────────────────────────────

#[cfg(unix)]
static NEXT_SOCK_SEQ: AtomicU64 = AtomicU64::new(1);

/// Bytes in the worker handshake token (32 hex characters).
const WORKER_TOKEN_LEN: usize = 32;

/// A fresh secret handed to the worker process, so only *our* child can attach
/// to the worker socket. The Windows transport is a loopback TCP port that any
/// local process could dial, so the worker proves it holds this token before
/// the pipeline trusts the connection.
fn new_worker_token() -> Result<String, String> {
    let mut raw = [0u8; WORKER_TOKEN_LEN / 2];
    getrandom::getrandom(&mut raw).map_err(|e| format!("Generate media worker token: {e}"))?;
    Ok(raw.iter().map(|b| format!("{b:02x}")).collect())
}

/// The release bundle that hosts the invisible/visible surfaces on this OS.
fn release_bundle_path(flutter_ui: &Path) -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        flutter_ui.join("build/windows/x64/runner/Release/flutter_ui.exe")
    }
    #[cfg(not(target_os = "windows"))]
    {
        flutter_ui.join("build/linux/x64/release/bundle/flutter_ui")
    }
}

/// The `flutter build` command that produces [`release_bundle_path`].
fn release_build_hint() -> &'static str {
    #[cfg(target_os = "windows")]
    {
        "flutter build windows --release"
    }
    #[cfg(not(target_os = "windows"))]
    {
        "flutter build linux --release"
    }
}

/// Launches the render worker for `surface`; it dials back to `endpoint`
/// (`<path>` on Unix, `127.0.0.1:<port>` on Windows) with `token`.
fn launch_worker(
    surface: RenderSurfaceMode,
    endpoint: &Path,
    token: &str,
) -> Result<Child, String> {
    let root = workspace_root();
    let flutter_ui = root.join("flutter_ui");

    let mut cmd = match surface {
        RenderSurfaceMode::InvisibleWindow | RenderSurfaceMode::VisibleWindow => {
            let bin = release_bundle_path(&flutter_ui);
            if !bin.exists() {
                return Err(format!(
                    "Release Flutter bundle missing at {}. Run `{}`.",
                    bin.display(),
                    release_build_hint()
                ));
            }
            #[cfg(unix)]
            {
                let has_display = std::env::var("DISPLAY").is_ok_and(|s| !s.is_empty())
                    || std::env::var("WAYLAND_DISPLAY").is_ok_and(|s| !s.is_empty());
                if !has_display {
                    return Err(format!(
                        "{surface:?} requires DISPLAY or WAYLAND_DISPLAY; use HeadlessOffscreen when running displayless."
                    ));
                }
            }
            let mut cmd = Command::new(&bin);
            cmd.arg("--parabola-media-worker");
            cmd
        }
        RenderSurfaceMode::HeadlessOffscreen => {
            let sdk = resolve_flutter_sdk_paths().ok_or_else(|| {
                "Flutter SDK / flutter_tester not found on PATH for HeadlessOffscreen mode"
                    .to_string()
            })?;
            let dill = ensure_media_worker_dill(&root, &sdk)?;
            let assets_dir = flutter_ui.join("build/flutter_assets");
            let mut cmd = Command::new(&sdk.flutter_tester);
            cmd.arg("--non-interactive")
                .arg("--run-forever")
                .arg("--disable-vm-service")
                .arg("--skia-deterministic-rendering")
                .arg(format!("--flutter-assets-dir={}", assets_dir.display()))
                .arg(format!("--icu-data-file-path={}", sdk.icudtl_dat.display()))
                .arg(&dill);
            #[cfg(unix)]
            cmd.env_remove("DISPLAY").env_remove("WAYLAND_DISPLAY");
            cmd
        }
    };

    cmd.current_dir(&flutter_ui)
        .env("PARABOLA_MEDIA_WORKER", "1")
        .env("PARABOLA_MEDIA_SURFACE", surface.env_value())
        .env("PARABOLA_MEDIA_SOCKET", endpoint)
        .env("PARABOLA_MEDIA_TOKEN", token)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("Spawn media worker for {surface:?}: {e}"))
}

/// Waits for the worker to dial back, failing fast if the child exits first.
fn await_worker_connection<T>(
    child: &mut Child,
    surface: RenderSurfaceMode,
    mut accept: impl FnMut() -> std::io::Result<T>,
) -> Result<T, String> {
    let deadline = Instant::now() + Duration::from_secs(15);
    loop {
        match accept() {
            Ok(conn) => return Ok(conn),
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                if let Some(status) = child
                    .try_wait()
                    .map_err(|we| format!("Wait worker startup: {we}"))?
                {
                    let mut err_msg = String::new();
                    if let Some(mut stderr) = child.stderr.take() {
                        let _ = stderr.read_to_string(&mut err_msg);
                    }
                    return Err(format!(
                        "Flutter media worker ({surface:?}) exited during startup with {status}: {}",
                        err_msg.trim()
                    ));
                }
                if Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err(format!(
                        "Timed out waiting 15s for Flutter media worker ({surface:?}) to connect"
                    ));
                }
                std::thread::sleep(Duration::from_millis(12));
            }
            Err(e) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(format!("Accept media socket failed: {e}"));
            }
        }
    }
}

/// Puts an accepted connection into request/response mode and verifies the
/// worker handshake token (see [`new_worker_token`]).
fn attach_worker_stream(stream: &mut WorkerStream, token: &str) -> Result<(), String> {
    stream
        .set_nonblocking(false)
        .map_err(|e| format!("Configure accepted media socket: {e}"))?;
    stream.set_read_timeout(Some(Duration::from_secs(5))).ok();
    let mut got = [0u8; WORKER_TOKEN_LEN];
    stream
        .read_exact(&mut got)
        .map_err(|e| format!("Read media worker handshake: {e}"))?;
    if got.as_slice() != token.as_bytes() {
        return Err("Media worker handshake rejected: token mismatch".to_string());
    }
    stream.set_read_timeout(Some(Duration::from_secs(20))).ok();
    Ok(())
}

fn ensure_media_worker_dill(root: &Path, sdk: &FlutterSdkPaths) -> Result<PathBuf, String> {
    let flutter_ui = root.join("flutter_ui");
    let build_dir = flutter_ui.join("build");
    let dill_path = build_dir.join("media_worker.dill");
    let assets_dir = build_dir.join("flutter_assets");

    if !assets_dir.exists() {
        return Err(format!(
            "Flutter asset bundle missing at {}. Run `flutter build linux --release` or `flutter build bundle` first.",
            assets_dir.display()
        ));
    }

    let newest_src_mtime = [
        flutter_ui.join("lib/main.dart"),
        flutter_ui.join("lib/media/production_models.dart"),
        flutter_ui.join("lib/media/production_stage_host.dart"),
        flutter_ui.join("lib/media/media_worker.dart"),
        flutter_ui.join("lib/screens/acg_view_screen.dart"),
        flutter_ui.join("lib/screens/acg_globe_painter.dart"),
        flutter_ui.join("lib/screens/chart_wheel_painter.dart"),
    ]
    .iter()
    .filter_map(|p| fs::metadata(p).and_then(|m| m.modified()).ok())
    .max()
    .unwrap_or(SystemTime::UNIX_EPOCH);

    let needs_rebuild = match fs::metadata(&dill_path).and_then(|m| m.modified()) {
        Ok(t) => t < newest_src_mtime,
        Err(_) => true,
    };

    if needs_rebuild {
        let out = Command::new(&sdk.dartaotruntime)
            .current_dir(&flutter_ui)
            .arg(&sdk.frontend_server_snapshot)
            .arg("--sdk-root")
            .arg(&sdk.patched_sdk)
            .arg("--target=flutter")
            .arg("--no-print-incremental-dependencies")
            .arg("--packages")
            .arg(flutter_ui.join(".dart_tool/package_config.json"))
            .arg("--output-dill")
            .arg(&dill_path)
            .arg("package:flutter_ui/main.dart")
            .output()
            .map_err(|e| format!("Failed to launch frontend_server_aot: {e}"))?;
        if !out.status.success() {
            return Err(format!(
                "Failed compiling media_worker.dill (exit {}): {}",
                out.status,
                String::from_utf8_lossy(&out.stderr)
            ));
        }
    }

    Ok(dill_path)
}

#[derive(Debug, Clone, Copy)]
struct CapturedFrameHeader {
    vsync_stalled: bool,
    layout_paint_us: u32,
    raster_us: u32,
    readback_us: u32,
    byte_len: usize,
}

struct FlutterRenderWorker {
    surface: RenderSurfaceMode,
    /// `<path>` on Unix, `127.0.0.1:<port>` on Windows.
    sock_path: PathBuf,
    stream: WorkerStream,
    child: Child,
    child_pid: u32,
}

impl FlutterRenderWorker {
    fn spawn(surface: RenderSurfaceMode) -> Result<Self, String> {
        #[cfg(unix)]
        {
            Self::spawn_unix(surface)
        }
        #[cfg(windows)]
        {
            Self::spawn_windows(surface)
        }
        #[cfg(all(not(unix), not(windows)))]
        {
            Err(format!(
                "{surface:?}: the Flutter media render worker is not available on this platform yet"
            ))
        }
    }

    #[cfg(unix)]
    fn spawn_unix(surface: RenderSurfaceMode) -> Result<Self, String> {
        let seq = NEXT_SOCK_SEQ.fetch_add(1, Ordering::Relaxed);
        let sock_path =
            std::env::temp_dir().join(format!("parabola_media_{}_{seq}.sock", std::process::id()));
        let _ = fs::remove_file(&sock_path);
        let token = new_worker_token()?;

        let listener = UnixListener::bind(&sock_path)
            .map_err(|e| format!("Bind unix socket {}: {e}", sock_path.display()))?;
        listener
            .set_nonblocking(true)
            .map_err(|e| format!("Set nonblocking unix listener: {e}"))?;

        let mut child = match launch_worker(surface, &sock_path, &token) {
            Ok(child) => child,
            Err(e) => {
                let _ = fs::remove_file(&sock_path);
                return Err(e);
            }
        };

        let mut stream = match await_worker_connection(&mut child, surface, || {
            listener.accept().map(|(stream, _)| stream)
        }) {
            Ok(stream) => stream,
            Err(e) => {
                let _ = fs::remove_file(&sock_path);
                return Err(e);
            }
        };

        if let Err(e) = attach_worker_stream(&mut stream, &token) {
            let _ = child.kill();
            let _ = child.wait();
            let _ = fs::remove_file(&sock_path);
            return Err(e);
        }

        let child_pid = child.id();
        Ok(Self {
            surface,
            sock_path,
            stream,
            child,
            child_pid,
        })
    }

    /// Windows spawn path: the same worker protocol over a
    /// `127.0.0.1:<ephemeral>` TCP socket (the Dart VM exposes no Unix domain
    /// sockets on Windows) and no display-server requirement.
    #[cfg(windows)]
    fn spawn_windows(surface: RenderSurfaceMode) -> Result<Self, String> {
        let listener = TcpListener::bind(("127.0.0.1", 0u16))
            .map_err(|e| format!("Bind worker TCP listener: {e}"))?;
        listener
            .set_nonblocking(true)
            .map_err(|e| format!("Set nonblocking TCP listener: {e}"))?;
        let port = listener
            .local_addr()
            .map_err(|e| format!("Read worker TCP address: {e}"))?
            .port();
        let sock_path = PathBuf::from(format!("127.0.0.1:{port}"));
        let token = new_worker_token()?;

        let mut child = launch_worker(surface, &sock_path, &token)?;

        let mut stream =
            await_worker_connection(&mut child, surface, || listener.accept().map(|(s, _)| s))?;

        if let Err(e) = attach_worker_stream(&mut stream, &token) {
            let _ = child.kill();
            let _ = child.wait();
            return Err(e);
        }

        let child_pid = child.id();
        Ok(Self {
            surface,
            sock_path,
            stream,
            child,
            child_pid,
        })
    }

    fn send_packet(&mut self, msg_type: u8, json_bytes: &[u8]) -> Result<(), String> {
        let mut hdr = [0u8; 5];
        hdr[0] = msg_type;
        hdr[1..5].copy_from_slice(&(json_bytes.len() as u32).to_le_bytes());
        self.stream
            .write_all(&hdr)
            .map_err(|e| format!("Write media packet header: {e}"))?;
        if !json_bytes.is_empty() {
            self.stream
                .write_all(json_bytes)
                .map_err(|e| format!("Write media packet body: {e}"))?;
        }
        self.stream
            .flush()
            .map_err(|e| format!("Flush media socket: {e}"))
    }

    fn init_static_scene(&mut self, data: &WireSceneStaticData) -> Result<(), String> {
        let payload =
            serde_json::to_vec(data).map_err(|e| format!("Serialize WireSceneStaticData: {e}"))?;
        self.send_packet(1, &payload)?;
        let mut ack = [0u8; 5];
        self.stream
            .read_exact(&mut ack)
            .map_err(|e| format!("Read static-scene ack ({:?}): {e}", self.surface))?;
        if ack[0] != 0 {
            let err_len = u32::from_le_bytes([ack[1], ack[2], ack[3], ack[4]]) as usize;
            let mut err_buf = vec![0u8; err_len.min(65536)];
            if !err_buf.is_empty() {
                let _ = self.stream.read_exact(&mut err_buf);
            }
            return Err(format!(
                "Worker static-scene init failed: {}",
                String::from_utf8_lossy(&err_buf)
            ));
        }
        Ok(())
    }

    fn render_frame_into(
        &mut self,
        cmd: &WireFrameCommand<'_>,
        dest: &mut Vec<u8>,
    ) -> Result<CapturedFrameHeader, String> {
        let payload =
            serde_json::to_vec(cmd).map_err(|e| format!("Serialize WireFrameCommand: {e}"))?;
        self.send_packet(2, &payload)?;

        let mut head5 = [0u8; 5];
        self.stream
            .read_exact(&mut head5)
            .map_err(|e| format!("Read frame header prefix ({:?}): {e}", self.surface))?;
        if head5[0] != 0 {
            let err_len = u32::from_le_bytes([head5[1], head5[2], head5[3], head5[4]]) as usize;
            let mut err_buf = vec![0u8; err_len.min(65536)];
            if !err_buf.is_empty() {
                let _ = self.stream.read_exact(&mut err_buf);
            }
            return Err(format!(
                "Worker frame render failed: {}",
                String::from_utf8_lossy(&err_buf)
            ));
        }

        let mut rest27 = [0u8; 27];
        self.stream
            .read_exact(&mut rest27)
            .map_err(|e| format!("Read frame telemetry header: {e}"))?;

        let mut full = [0u8; 32];
        full[..5].copy_from_slice(&head5);
        full[5..].copy_from_slice(&rest27);

        let vsync_stalled = (full[1] & 1) != 0;
        let layout_paint_us = u32::from_le_bytes(full[4..8].try_into().unwrap());
        let raster_us = u32::from_le_bytes(full[8..12].try_into().unwrap());
        let readback_us = u32::from_le_bytes(full[12..16].try_into().unwrap());
        let frame_index = u64::from_le_bytes(full[16..24].try_into().unwrap());
        let byte_len = u64::from_le_bytes(full[24..32].try_into().unwrap()) as usize;

        if frame_index != cmd.frame_index {
            return Err(format!(
                "Worker frame desync: requested {} but received {}",
                cmd.frame_index, frame_index
            ));
        }

        if dest.len() != byte_len {
            dest.resize(byte_len, 0);
        }
        self.stream
            .read_exact(&mut dest[..byte_len])
            .map_err(|e| format!("Read {byte_len} RGBA bytes from worker: {e}"))?;

        Ok(CapturedFrameHeader {
            vsync_stalled,
            layout_paint_us,
            raster_us,
            readback_us,
            byte_len,
        })
    }

    fn force_kill(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Drop for FlutterRenderWorker {
    fn drop(&mut self) {
        let _ = self.send_packet(9, &[]);
        let _ = self.stream.shutdown(std::net::Shutdown::Both);
        let wait_deadline = Instant::now() + Duration::from_millis(250);
        loop {
            match self.child.try_wait() {
                Ok(Some(_)) => break,
                Ok(None) if Instant::now() < wait_deadline => {
                    std::thread::sleep(Duration::from_millis(10));
                }
                _ => {
                    let _ = self.child.kill();
                    let _ = self.child.wait();
                    break;
                }
            }
        }
        // Unix sockets live on disk; on Windows `sock_path` is a `host:port`
        // string and this removal simply fails, which is harmless.
        let _ = fs::remove_file(&self.sock_path);
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// 7. Bounded Ring-Buffer Streaming FFmpeg Video Sink (§5 & §7)
// ─────────────────────────────────────────────────────────────────────────────

static NEXT_WAV_SEQ: AtomicU64 = AtomicU64::new(1);

fn build_sine_wav_bytes(freq_hz: f64, duration_sec: f64) -> Vec<u8> {
    const SAMPLE_RATE: u32 = 48_000;
    const CHANNELS: u16 = 1;
    const BITS_PER_SAMPLE: u16 = 16;
    let total_samples = ((duration_sec.max(0.1)) * SAMPLE_RATE as f64).round() as usize;
    let data_bytes = (total_samples * 2) as u32;
    let riff_chunk_size = 36u32.saturating_add(data_bytes);
    let byte_rate = SAMPLE_RATE * (CHANNELS as u32) * (BITS_PER_SAMPLE as u32 / 8);
    let block_align = CHANNELS * (BITS_PER_SAMPLE / 8);

    let mut out = Vec::with_capacity(44 + data_bytes as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_chunk_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&CHANNELS.to_le_bytes());
    out.extend_from_slice(&SAMPLE_RATE.to_le_bytes());
    out.extend_from_slice(&byte_rate.to_le_bytes());
    out.extend_from_slice(&block_align.to_le_bytes());
    out.extend_from_slice(&BITS_PER_SAMPLE.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());

    let fade_samples = (SAMPLE_RATE as usize / 100).min(total_samples / 2).max(1);
    let amp = 8192.0f64;
    let omega = std::f64::consts::TAU * freq_hz.clamp(20.0, 20_000.0) / SAMPLE_RATE as f64;
    for i in 0..total_samples {
        let env = if i < fade_samples {
            i as f64 / fade_samples as f64
        } else if i + fade_samples > total_samples {
            (total_samples - i) as f64 / fade_samples as f64
        } else {
            1.0
        };
        let sample = ((i as f64 * omega).sin() * amp * env)
            .round()
            .clamp(-32767.0, 32767.0) as i16;
        out.extend_from_slice(&sample.to_le_bytes());
    }
    out
}

fn write_sine_wav_file(path: &Path, freq_hz: f64, duration_sec: f64) -> Result<(), String> {
    let bytes = build_sine_wav_bytes(freq_hz, duration_sec);
    fs::write(path, bytes).map_err(|e| format!("Write WAV audio {}: {e}", path.display()))
}

struct FfmpegVideoSink {
    filled_tx: Option<mpsc::SyncSender<Vec<u8>>>,
    free_rx: mpsc::Receiver<Vec<u8>>,
    writer_handle: Option<std::thread::JoinHandle<Result<f64, String>>>,
    output_path: String,
    temp_audio_path: Option<PathBuf>,
    sync_stalls: u64,
}

impl Drop for FfmpegVideoSink {
    fn drop(&mut self) {
        self.filled_tx.take();
        if let Some(h) = self.writer_handle.take() {
            let _ = h.join();
        }
        if let Some(p) = self.temp_audio_path.take() {
            let _ = fs::remove_file(p);
        }
    }
}

impl FfmpegVideoSink {
    #[allow(clippy::too_many_arguments)]
    fn spawn_with_bin(
        ffmpeg_bin: &str,
        width: u32,
        height: u32,
        fps: FrameRate,
        duration_sec: f64,
        format: VideoOutputFormat,
        audio: &AudioTrackSpec,
        output_path: &str,
    ) -> Result<Self, String> {
        if let Some(parent) = Path::new(output_path).parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("Create output directory {}: {e}", parent.display()))?;
            }
        }

        let mut args: Vec<String> = vec![
            "-y".into(),
            "-hide_banner".into(),
            "-loglevel".into(),
            "error".into(),
            "-f".into(),
            "rawvideo".into(),
            "-pix_fmt".into(),
            "rgba".into(),
            "-video_size".into(),
            format!("{width}x{height}"),
            "-framerate".into(),
            format!("{}/{}", fps.num, fps.den),
            "-i".into(),
            "pipe:0".into(),
        ];

        let mut has_audio = false;
        let mut temp_audio_path: Option<PathBuf> = None;
        match audio {
            AudioTrackSpec::None => {}
            AudioTrackSpec::SineTone { frequency_hz } => {
                // Generate 48 kHz mono 16-bit PCM WAV in Rust so FFmpeg needs zero libavdevice/lavfi.
                let wav_seq = NEXT_WAV_SEQ.fetch_add(1, Ordering::Relaxed);
                let wav_path = std::env::temp_dir().join(format!(
                    "parabola_audio_{}_{}.wav",
                    std::process::id(),
                    wav_seq
                ));
                write_sine_wav_file(&wav_path, *frequency_hz, duration_sec)?;
                args.extend([
                    "-f".into(),
                    "wav".into(),
                    "-i".into(),
                    wav_path.to_string_lossy().to_string(),
                ]);
                temp_audio_path = Some(wav_path);
                has_audio = true;
            }
            AudioTrackSpec::File { path } => {
                args.extend(["-i".into(), path.clone()]);
                has_audio = true;
            }
        }

        args.extend(["-map".into(), "0:v:0".into()]);
        if has_audio {
            args.extend([
                "-map".into(),
                "1:a:0".into(),
                "-c:a".into(),
                if format == VideoOutputFormat::WebmAlphaVp9 {
                    "libopus".into()
                } else {
                    "aac".into()
                },
                "-b:a".into(),
                "128k".into(),
                "-shortest".into(),
            ]);
        }

        match format {
            VideoOutputFormat::Mp4H264 => {
                args.extend([
                    "-c:v".into(),
                    "libx264".into(),
                    "-preset".into(),
                    "veryfast".into(),
                    "-crf".into(),
                    "18".into(),
                    "-pix_fmt".into(),
                    "yuv420p".into(),
                    "-movflags".into(),
                    "+faststart".into(),
                ]);
            }
            VideoOutputFormat::MovAlphaQtrle => {
                args.extend([
                    "-c:v".into(),
                    "qtrle".into(),
                    "-pix_fmt".into(),
                    "argb".into(),
                ]);
            }
            VideoOutputFormat::WebmAlphaVp9 => {
                args.extend([
                    "-c:v".into(),
                    "libvpx-vp9".into(),
                    "-pix_fmt".into(),
                    "yuva420p".into(),
                    "-b:v".into(),
                    "2M".into(),
                    "-auto-alt-ref".into(),
                    "0".into(),
                ]);
            }
        }
        args.push(output_path.to_string());

        let mut child = match Command::new(ffmpeg_bin)
            .args(&args)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
        {
            Ok(c) => c,
            Err(e) => {
                if let Some(p) = temp_audio_path.take() {
                    let _ = fs::remove_file(p);
                }
                return Err(format!("Failed to spawn ffmpeg ({ffmpeg_bin}): {e}"));
            }
        };

        let mut stdin = child
            .stdin
            .take()
            .ok_or_else(|| "FFmpeg stdin pipe unavailable".to_string())?;
        let stderr = child.stderr.take();

        const POOL_SLOTS: usize = 4;
        let frame_bytes = (width as usize) * (height as usize) * 4;
        let (filled_tx, filled_rx) = mpsc::sync_channel::<Vec<u8>>(POOL_SLOTS);
        let (free_tx, free_rx) = mpsc::sync_channel::<Vec<u8>>(POOL_SLOTS);
        for _ in 0..POOL_SLOTS {
            let _ = free_tx.send(vec![0u8; frame_bytes]);
        }

        let writer_handle = match std::thread::Builder::new()
            .name("parabola-ffmpeg-pipe".into())
            .spawn(move || -> Result<f64, String> {
                let stderr_thread = std::thread::spawn(move || {
                    let mut buf = String::new();
                    if let Some(err) = stderr {
                        let mut reader = BufReader::new(err);
                        let _ = reader.read_to_string(&mut buf);
                    }
                    buf
                });

                let mut total_encode_ns = 0u128;
                let mut write_err: Option<String> = None;

                while let Ok(frame_buf) = filled_rx.recv() {
                    if write_err.is_none() {
                        let enc_t0 = Instant::now();
                        if let Err(e) = stdin.write_all(&frame_buf) {
                            write_err = Some(format!("FFmpeg pipe write failed: {e}"));
                        } else {
                            total_encode_ns += enc_t0.elapsed().as_nanos();
                        }
                    }
                    // Non-blocking return: externally allocated buffers (e.g. unit/determinism tests)
                    // must not deadlock when the 4-slot pre-allocated pool is already full.
                    let _ = free_tx.try_send(frame_buf);
                }

                drop(stdin);
                let status = child
                    .wait()
                    .map_err(|e| format!("Wait ffmpeg process: {e}"))?;
                let stderr_text = stderr_thread.join().unwrap_or_default();

                if let Some(we) = write_err {
                    return Err(format!("{we} ({})", stderr_text.trim()));
                }
                if !status.success() {
                    return Err(format!(
                        "FFmpeg exited with status {}: {}",
                        status,
                        stderr_text.trim()
                    ));
                }
                Ok(total_encode_ns as f64 / 1_000_000.0)
            }) {
            Ok(h) => h,
            Err(e) => {
                if let Some(p) = temp_audio_path.take() {
                    let _ = fs::remove_file(p);
                }
                return Err(format!("Spawn ffmpeg pipe thread: {e}"));
            }
        };

        Ok(Self {
            filled_tx: Some(filled_tx),
            free_rx,
            writer_handle: Some(writer_handle),
            output_path: output_path.to_string(),
            temp_audio_path,
            sync_stalls: 0,
        })
    }

    fn checkout_buffer(&mut self) -> Result<Vec<u8>, String> {
        match self.free_rx.try_recv() {
            Ok(b) => Ok(b),
            Err(mpsc::TryRecvError::Empty) => {
                self.sync_stalls = self.sync_stalls.saturating_add(1);
                self.free_rx
                    .recv()
                    .map_err(|_| "FFmpeg encoder ring buffer disconnected".to_string())
            }
            Err(mpsc::TryRecvError::Disconnected) => {
                Err("FFmpeg encoder ring buffer disconnected".to_string())
            }
        }
    }

    fn submit_filled(&self, buf: Vec<u8>) -> Result<(), String> {
        self.filled_tx
            .as_ref()
            .ok_or_else(|| "FFmpeg sink already closed".to_string())?
            .send(buf)
            .map_err(|_| "FFmpeg encoder thread terminated early".to_string())
    }

    fn finish(mut self) -> Result<(f64, u64), String> {
        self.filled_tx.take();
        let encode_ms = match self.writer_handle.take() {
            Some(h) => h
                .join()
                .map_err(|_| "FFmpeg writer thread panicked".to_string())??,
            None => 0.0,
        };
        if let Some(p) = self.temp_audio_path.take() {
            let _ = fs::remove_file(p);
        }
        let bytes = fs::metadata(&self.output_path)
            .map(|m| m.len())
            .map_err(|e| format!("Stat finished video {}: {e}", self.output_path))?;
        Ok((encode_ms, bytes))
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// 8. Frame Builder, Statistics & Alpha Verification
// ─────────────────────────────────────────────────────────────────────────────

struct FrameRenderSpec<'a> {
    scene: MediaSceneKind,
    frame_index: u64,
    time_sec: f64,
    timestamp_us: i64,
    total_frames: u64,
    width: u32,
    height: u32,
    fps: FrameRate,
    theme: MediaThemePreset,
    transparent_background: bool,
    capture_method: MediaCaptureMethod,
    cache: &'a EphemerisTimelineCache,
    overlays: &'a [MediaOverlaySpec],
    patch: Option<&'a MediaScenePatch>,
    script_driven: bool,
    time_warp: &'a [[f64; 2]],
}

/// Sky progress at `t` seconds under `warp` keyframes; `linear` when there are none.
pub fn warp_sky_progress(t: f64, warp: &[[f64; 2]], linear: f64) -> f64 {
    let (Some(first), Some(last)) = (warp.first(), warp.last()) else {
        return linear;
    };
    if t <= first[0] {
        return first[1].clamp(0.0, 1.0);
    }
    for k in warp.windows(2) {
        let ([t0, p0], [t1, p1]) = (k[0], k[1]);
        if t <= t1 {
            let f = if t1 > t0 { (t - t0) / (t1 - t0) } else { 1.0 };
            return (p0 + (p1 - p0) * f).clamp(0.0, 1.0);
        }
    }
    last[1].clamp(0.0, 1.0)
}

fn render_cached_frame(
    worker: &mut FlutterRenderWorker,
    spec: &FrameRenderSpec<'_>,
    dest: &mut Vec<u8>,
) -> Result<CapturedFrameHeader, String> {
    let total = spec.total_frames.max(1);
    let progress = if total <= 1 {
        0.0
    } else {
        (spec.frame_index as f64 / (total - 1) as f64).clamp(0.0, 1.0)
    };
    let sky = warp_sky_progress(spec.time_sec, spec.time_warp, progress);
    let (jd_ut, planets, aspects) = spec.cache.evaluate_at_progress(sky);
    let cmd = build_frame_payload(
        spec.scene,
        spec.frame_index,
        spec.time_sec,
        spec.timestamp_us,
        total,
        spec.width,
        spec.height,
        spec.fps,
        spec.theme,
        spec.transparent_background,
        spec.capture_method,
        spec.cache,
        jd_ut,
        &planets,
        &aspects,
        spec.overlays,
        spec.patch,
        if spec.script_driven { 0 } else { spec.cache.natal_anchor().planets.len() },
    );
    worker.render_frame_into(&cmd, dest)
}

fn build_frame_payload<'a>(
    spec_scene: MediaSceneKind,
    frame_index: u64,
    time_sec: f64,
    timestamp_us: i64,
    total_frames: u64,
    width: u32,
    height: u32,
    fps: FrameRate,
    mut theme: MediaThemePreset,
    transparent_background: bool,
    capture_method: MediaCaptureMethod,
    cache: &'a EphemerisTimelineCache,
    jd_ut: f64,
    planets: &'a [AnalyzedPlanet],
    aspects: &'a [AnalyzedAspect],
    overlays: &'a [MediaOverlaySpec],
    patch: Option<&MediaScenePatch>,
    planet_count: usize,
) -> WireFrameCommand<'a> {
    let natal = cache.natal_anchor();
    let progress = if total_frames <= 1 {
        0.0
    } else {
        (frame_index as f64 / (total_frames - 1) as f64).clamp(0.0, 1.0)
    };
    if transparent_background || spec_scene == MediaSceneKind::TransparencyAlpha {
        theme = MediaThemePreset::TransparentStage;
    } else if spec_scene == MediaSceneKind::StandardChart
        && progress >= 0.5
        && patch.is_none()
        && planet_count > 0
    {
        theme = MediaThemePreset::HelioGold;
    }

    let lon_off = patch.and_then(|p| p.globe_lon_offset_deg).unwrap_or(0.0);
    let zoom_ovr = patch.and_then(|p| p.globe_zoom_override);
    let (globe_lon_deg, globe_lat_deg, globe_zoom) =
        deterministic_acg_camera(time_sec, lon_off, zoom_ovr);

    let focus_bodies = ["Venus", "Sun", "Jupiter", "Mars"];
    let focus_angles = ["ASC", "MC", "DSC", "IC"];
    let focus_idx = ((time_sec * 0.9).floor() as usize) % focus_bodies.len();
    let city_count = cache.acg_map.cities.len();
    let paran_count = cache.acg_map.parans.len();

    let highlighted_planet_index = patch.and_then(|p| p.highlighted_planet_index).or_else(|| {
        if planet_count > 0
            && matches!(
                spec_scene,
                MediaSceneKind::AnimatedChart
                    | MediaSceneKind::CombinedScene
                    | MediaSceneKind::StandardChart
            )
        {
            Some((frame_index / 10) as usize % planet_count.min(7))
        } else {
            None
        }
    });

    let acg2d_blend = patch
        .and_then(|p| p.acg2d_blend_override)
        .unwrap_or_else(|| {
            if spec_scene == MediaSceneKind::AcgGlobe && progress > 0.72 {
                ((progress - 0.72) / 0.28).clamp(0.0, 1.0)
            } else {
                0.0
            }
        });

    WireFrameCommand {
        frame_index,
        timestamp_us,
        fps_num: fps.num,
        fps_den: fps.den,
        width,
        height,
        scene_kind: spec_scene,
        theme_preset: theme,
        transparent_background: transparent_background
            || spec_scene == MediaSceneKind::TransparencyAlpha,
        capture_method,
        jd_ut,
        planets,
        outer_planets: if matches!(
            spec_scene,
            MediaSceneKind::StandardChart
                | MediaSceneKind::AnimatedChart
                | MediaSceneKind::CombinedScene
        ) {
            &natal.planets
        } else {
            &[]
        },
        aspects,
        lots: &natal.lots,
        cusps: &natal.cusps,
        highlighted_planet_index,
        hovered_planet: if matches!(
            spec_scene,
            MediaSceneKind::AcgGlobe | MediaSceneKind::CombinedScene
        ) {
            Some(focus_bodies[focus_idx])
        } else {
            None
        },
        hovered_angle: if matches!(
            spec_scene,
            MediaSceneKind::AcgGlobe | MediaSceneKind::CombinedScene
        ) {
            Some(focus_angles[focus_idx])
        } else {
            None
        },
        highlighted_paran_index: if paran_count > 0 {
            Some(((time_sec * 1.2) as usize) % paran_count)
        } else {
            None
        },
        selected_city_index: if city_count > 0 {
            Some(((time_sec * 0.6) as usize) % city_count)
        } else {
            None
        },
        globe_lon_deg,
        globe_lat_deg,
        globe_zoom,
        acg2d_blend,
        transition_progress: progress,
        overlays,
    }
}

fn inspect_alpha(rgba: &[u8]) -> AlphaInspectionSummary {
    let mut has_transparent = false;
    let mut has_translucent = false;
    let mut has_opaque = false;
    let corner_alpha = rgba.get(3).copied().unwrap_or(255);
    for chunk in rgba.chunks_exact(4) {
        let a = chunk[3];
        if a == 0 {
            has_transparent = true;
        } else if a == 255 {
            has_opaque = true;
        } else {
            has_translucent = true;
        }
        if has_transparent && has_translucent && has_opaque {
            break;
        }
    }
    AlphaInspectionSummary {
        has_fully_transparent_pixels: has_transparent,
        has_translucent_pixels: has_translucent,
        has_opaque_pixels: has_opaque,
        corner_alpha,
    }
}

fn percentile_ms(sorted_ms: &[f64], p: f64) -> f64 {
    if sorted_ms.is_empty() {
        return 0.0;
    }
    let idx = ((sorted_ms.len() - 1) as f64 * p).round() as usize;
    sorted_ms[idx.min(sorted_ms.len() - 1)]
}

fn max_channel_diff(a: &[u8], b: &[u8]) -> u8 {
    let mut max_d = 0u8;
    for (&x, &y) in a.iter().zip(b.iter()) {
        let d = x.abs_diff(y);
        if d > max_d {
            max_d = d;
            if max_d == 255 {
                break;
            }
        }
    }
    max_d
}

// ─────────────────────────────────────────────────────────────────────────────
// 9. Public Production Pipeline, Benchmark Suite & Determinism Verification
// ─────────────────────────────────────────────────────────────────────────────

pub fn render_media_production(
    spec: &MediaProductionSpec,
) -> Result<MediaProductionResult, String> {
    let ctx = ExecCtx::root(OperationType::Other("MediaProduction"));
    let res = render_media_production_inner(spec);
    match &res {
        Ok(_) => ctx.record(Status::Ok),
        Err(reason) => ctx.record(Status::Error(reason.clone())),
    }
    res
}

fn render_media_production_inner(
    spec: &MediaProductionSpec,
) -> Result<MediaProductionResult, String> {
    if spec.width == 0 || spec.height == 0 {
        return Err("Video dimensions must be non-zero".to_string());
    }
    let fps = FrameRate::new(spec.fps.num, spec.fps.den)?;
    let total_frames = ((spec.duration_sec * fps.fps_f64()).round() as u64).max(1);

    let include_acg = matches!(
        spec.scene,
        MediaSceneKind::AcgGlobe | MediaSceneKind::CombinedScene
    );
    let cache = EphemerisTimelineCache::precompute(
        spec.jd_start_ut,
        spec.jd_span_days,
        spec.lat,
        spec.lon,
        &spec.hsys,
        include_acg,
    )?;

    let mut worker = FlutterRenderWorker::spawn(spec.surface)?;
    let static_wire = cache.to_wire_static_data(1, &format!("PARABOLA • {}", spec.scene.code()));
    worker.init_static_scene(&static_wire)?;

    let out_fmt = spec.output_format.unwrap_or_else(|| {
        VideoOutputFormat::infer_from_path(&spec.output_path, spec.transparent_background)
    });

    let ffmpeg_bin = resolve_ffmpeg_bin();
    let audio_duration_sec = (total_frames as f64 / fps.fps_f64()).max(0.1);
    let mut sink = if spec.encode_video {
        Some(FfmpegVideoSink::spawn_with_bin(
            &ffmpeg_bin,
            spec.width,
            spec.height,
            fps,
            audio_duration_sec,
            out_fmt,
            &spec.audio,
            &spec.output_path,
        )?)
    } else {
        None
    };

    let overlays = if spec.overlays.is_empty() && spec.scene == MediaSceneKind::OverlaysDemo {
        default_demo_overlays()
    } else {
        spec.overlays.clone()
    };

    let mut clock = VirtualMediaClock::new(fps);
    let gpu_paths = list_gpu_busy_sysfs();
    let self_pid = std::process::id();
    let cpu_self_start = read_proc_cpu_ticks(self_pid);
    let cpu_child_start = read_proc_cpu_ticks(worker.child_pid);
    let mut gpu_samples = Vec::new();

    let mut scratch_buf = vec![0u8; (spec.width as usize) * (spec.height as usize) * 4];
    let mut frame_times_ms = Vec::with_capacity(total_frames as usize);
    let mut layout_us_sum = 0u64;
    let mut raster_us_sum = 0u64;
    let mut readback_us_sum = 0u64;
    let mut vsync_stalls = 0u64;
    let mut first_hash = String::new();
    let mut last_hash = String::new();
    let mut alpha_summary = None;

    let render_t0 = Instant::now();
    for frame_idx in 0..total_frames {
        let f_t0 = Instant::now();
        let ts = clock.tick_frame();
        let frame_spec = FrameRenderSpec {
            scene: spec.scene,
            frame_index: frame_idx,
            time_sec: ts.as_secs_f64(),
            timestamp_us: ts.as_micros_i64(),
            total_frames,
            width: spec.width,
            height: spec.height,
            fps,
            theme: spec.theme,
            transparent_background: spec.transparent_background,
            capture_method: spec.capture_method,
            cache: &cache,
            overlays: &overlays,
            patch: None,
            script_driven: spec.script_driven,
            time_warp: &spec.time_warp,
        };

        let mut buf = if let Some(s) = sink.as_mut() {
            s.checkout_buffer()?
        } else {
            std::mem::take(&mut scratch_buf)
        };

        let hdr = render_cached_frame(&mut worker, &frame_spec, &mut buf)?;
        if hdr.vsync_stalled {
            vsync_stalls += 1;
        }
        layout_us_sum += hdr.layout_paint_us as u64;
        raster_us_sum += hdr.raster_us as u64;
        readback_us_sum += hdr.readback_us as u64;

        if frame_idx == 0 {
            first_hash = blake3::hash(&buf[..hdr.byte_len]).to_hex().to_string();
            if spec.transparent_background || spec.scene == MediaSceneKind::TransparencyAlpha {
                alpha_summary = Some(inspect_alpha(&buf[..hdr.byte_len]));
            }
        }
        if frame_idx + 1 == total_frames {
            last_hash = blake3::hash(&buf[..hdr.byte_len]).to_hex().to_string();
        }

        if frame_idx % 5 == 0 {
            if let Some(g) = sample_gpu_busy_pct(&gpu_paths) {
                gpu_samples.push(g);
            }
        }

        if let Some(s) = sink.as_mut() {
            s.submit_filled(buf)?;
        } else {
            scratch_buf = buf;
        }

        frame_times_ms.push(f_t0.elapsed().as_secs_f64() * 1000.0);
    }

    let child_peak_mb = read_proc_peak_rss_mb(worker.child_pid);
    let self_peak_mb = read_proc_peak_rss_mb(self_pid);
    let cpu_child_end = read_proc_cpu_ticks(worker.child_pid);
    let cpu_self_end = read_proc_cpu_ticks(self_pid);

    let (encode_time_ms, output_bytes, sync_stalls) = if let Some(s) = sink.take() {
        let stalls = s.sync_stalls;
        let (enc_ms, bytes) = s.finish()?;
        (enc_ms, Some(bytes), stalls)
    } else {
        (0.0, None, 0)
    };

    drop(worker);

    let total_render_ms = render_t0.elapsed().as_secs_f64() * 1000.0;
    let total_render_sec = (total_render_ms / 1000.0).max(1e-6);
    let intended_duration_sec = total_frames as f64 / fps.fps_f64();
    let render_fps = total_frames as f64 / total_render_sec;
    let production_speed_x = intended_duration_sec / total_render_sec;

    let mut sorted = frame_times_ms.clone();
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let avg_frame_ms = frame_times_ms.iter().sum::<f64>() / total_frames as f64;

    let cpu_ticks_delta =
        cpu_self_end.saturating_sub(cpu_self_start) + cpu_child_end.saturating_sub(cpu_child_start);
    let cpu_utilization_pct = (cpu_ticks_delta as f64 / 100.0) / total_render_sec * 100.0;
    let gpu_utilization_pct = if gpu_samples.is_empty() {
        None
    } else {
        Some(gpu_samples.iter().sum::<f64>() / gpu_samples.len() as f64)
    };

    let metrics = MediaBenchmarkMetrics {
        label: format!(
            "{} | {:?} | {:?} | {}x{} @ {}fps",
            spec.scene.code(),
            spec.surface,
            spec.capture_method,
            spec.width,
            spec.height,
            spec.fps.num
        ),
        scene: spec.scene,
        surface: spec.surface,
        capture_method: spec.capture_method,
        width: spec.width,
        height: spec.height,
        fps,
        frames_rendered: total_frames,
        intended_duration_sec,
        total_render_ms,
        render_fps,
        production_speed_x,
        avg_frame_ms,
        p50_frame_ms: percentile_ms(&sorted, 0.50),
        p95_frame_ms: percentile_ms(&sorted, 0.95),
        p99_frame_ms: percentile_ms(&sorted, 0.99),
        avg_layout_paint_ms: (layout_us_sum as f64 / total_frames as f64) / 1000.0,
        avg_raster_ms: (raster_us_sum as f64 / total_frames as f64) / 1000.0,
        avg_readback_ms: (readback_us_sum as f64 / total_frames as f64) / 1000.0,
        ephemeris_compute_ms: cache.ephemeris_compute_ms,
        encode_time_ms,
        cpu_utilization_pct,
        gpu_utilization_pct,
        peak_memory_mb: child_peak_mb + self_peak_mb,
        frame_drops: 0,
        sync_stalls,
        vsync_stalls,
        output_bytes,
        alpha_verified: alpha_summary,
    };

    Ok(MediaProductionResult {
        output_path: if spec.encode_video {
            spec.output_path.clone()
        } else {
            String::new()
        },
        output_format: out_fmt,
        metrics,
        first_frame_hash: first_hash,
        last_frame_hash: last_hash,
    })
}

/// Runs the representative feasibility & multi-surface benchmark matrix (§4 & §9).
pub fn run_media_feasibility_suite(
    options: &MediaBenchmarkOptions,
) -> Result<MediaFeasibilitySuiteResult, String> {
    let caps = probe_media_capabilities();
    let mut vsync_probes = Vec::new();
    let mut runs = Vec::new();

    let temp_dir = std::env::temp_dir().join(format!("parabola_bench_{}", std::process::id()));
    fs::create_dir_all(&temp_dir).ok();

    // 1. Empirical Window VSync throttling check across available surfaces
    for &surface in &options.surfaces {
        if matches!(
            surface,
            RenderSurfaceMode::InvisibleWindow | RenderSurfaceMode::VisibleWindow
        ) && !caps.invisible_window_supported
        {
            continue;
        }
        if surface == RenderSurfaceMode::HeadlessOffscreen && !caps.headless_offscreen_supported {
            continue;
        }
        let probe_spec = MediaProductionSpec {
            scene: MediaSceneKind::AcgGlobe,
            output_path: String::new(),
            width: 640,
            height: 360,
            fps: FrameRate::new(30, 1)?,
            duration_sec: 4.0 / 30.0,
            surface,
            capture_method: MediaCaptureMethod::WindowVsyncScheduled,
            encode_video: false,
            ..Default::default()
        };
        if let Ok(res) = render_media_production(&probe_spec) {
            vsync_probes.push(VsyncProbeEntry {
                surface,
                frames_probed: res.metrics.frames_rendered,
                vsync_stalls: res.metrics.vsync_stalls,
                avg_frame_ms: res.metrics.avg_frame_ms,
            });
        }
    }

    // 2. Capture method comparison on Test A and Test D (Priority Globe) at primary 1280x720@30fps
    let primary_res = options.resolutions.first().copied().unwrap_or((1280, 720));
    let primary_fps = options.fps_list.first().copied().unwrap_or(30);
    for &surface in &options.surfaces {
        if matches!(
            surface,
            RenderSurfaceMode::InvisibleWindow | RenderSurfaceMode::VisibleWindow
        ) && !caps.invisible_window_supported
        {
            continue;
        }
        if surface == RenderSurfaceMode::HeadlessOffscreen && !caps.headless_offscreen_supported {
            continue;
        }
        for &capture in &options.capture_methods {
            for &scene in &[MediaSceneKind::StandardChart, MediaSceneKind::AcgGlobe] {
                if !options.tests.contains(&scene) {
                    continue;
                }
                let fps = FrameRate::new(primary_fps, 1)?;
                let frames = options.frames_per_run.max(5);
                let out_path = temp_dir
                    .join(format!("{}_{:?}_{:?}.mp4", scene.code(), surface, capture))
                    .to_string_lossy()
                    .to_string();
                let spec = MediaProductionSpec {
                    scene,
                    output_path: out_path.clone(),
                    width: primary_res.0,
                    height: primary_res.1,
                    fps,
                    duration_sec: frames as f64 / fps.fps_f64(),
                    surface,
                    capture_method: capture,
                    encode_video: options.encode_video,
                    ..Default::default()
                };
                if let Ok(res) = render_media_production(&spec) {
                    runs.push(res.metrics);
                }
                let _ = fs::remove_file(&out_path);
            }
        }
    }

    // 3. Full Test A-F coverage + Resolution (720p, 1080p) & FPS (30, 60) scaling on preferred surface
    let preferred_surface = if caps.invisible_window_supported {
        RenderSurfaceMode::InvisibleWindow
    } else {
        RenderSurfaceMode::HeadlessOffscreen
    };
    let best_capture = MediaCaptureMethod::SceneSync;

    for &scene in &options.tests {
        for &(w, h) in &options.resolutions {
            for &fps_num in &options.fps_list {
                // Skip duplicate (StandardChart/AcgGlobe, primary_res, primary_fps, preferred_surface, SceneSync) already in runs
                let already_ran = runs.iter().any(|r| {
                    r.scene == scene
                        && r.width == w
                        && r.height == h
                        && r.fps.num == fps_num
                        && r.surface == preferred_surface
                        && r.capture_method == best_capture
                });
                if already_ran {
                    continue;
                }
                let fps = FrameRate::new(fps_num, 1)?;
                let frames = options.frames_per_run.max(5);
                let transparent = scene == MediaSceneKind::TransparencyAlpha;
                let ext = if transparent { "mov" } else { "mp4" };
                let out_path = temp_dir
                    .join(format!("{}_{}x{}_{}.{ext}", scene.code(), w, h, fps_num))
                    .to_string_lossy()
                    .to_string();
                let spec = MediaProductionSpec {
                    scene,
                    output_path: out_path.clone(),
                    width: w,
                    height: h,
                    fps,
                    duration_sec: frames as f64 / fps.fps_f64(),
                    surface: preferred_surface,
                    capture_method: best_capture,
                    transparent_background: transparent,
                    encode_video: options.encode_video,
                    ..Default::default()
                };
                if let Ok(res) = render_media_production(&spec) {
                    runs.push(res.metrics);
                }
                let _ = fs::remove_file(&out_path);
            }
        }
    }

    let _ = fs::remove_dir_all(&temp_dir);
    Ok(MediaFeasibilitySuiteResult {
        capabilities: caps,
        vsync_probe_results: vsync_probes,
        runs,
    })
}

/// Executes determinism, bidirectional seek, live overlay edit, alpha round-trip,
/// FFmpeg error reporting, and worker loss recovery checks (§10).
pub fn run_determinism_and_reliability_suite(
    surface: Option<RenderSurfaceMode>,
) -> Result<MediaDeterminismSuiteResult, String> {
    let caps = probe_media_capabilities();
    let surface_mode = surface.unwrap_or(if caps.headless_offscreen_supported {
        RenderSurfaceMode::HeadlessOffscreen
    } else {
        RenderSurfaceMode::InvisibleWindow
    });

    let cache = EphemerisTimelineCache::precompute(2451545.0, 14.0, 40.7128, -74.0060, "W", true)?;
    let static_wire = cache.to_wire_static_data(1, "DETERMINISM & RELIABILITY CHECK");
    let fps = FrameRate::new(30, 1)?;
    let total_frames = 30u64;
    let mut clock = VirtualMediaClock::new(fps);
    let mut overlays = default_demo_overlays();
    let initial_overlays = overlays.clone();

    let mut worker = FlutterRenderWorker::spawn(surface_mode)?;
    worker.init_static_scene(&static_wire)?;

    let render_at = |w: &mut FlutterRenderWorker,
                     clk: &mut VirtualMediaClock,
                     fidx: u64,
                     scene: MediaSceneKind,
                     ovs: &[MediaOverlaySpec]|
     -> Result<Vec<u8>, String> {
        clk.seek_frame(fidx);
        let ts = clk.now();
        let frame_spec = FrameRenderSpec {
            scene,
            frame_index: fidx,
            time_sec: ts.as_secs_f64(),
            timestamp_us: ts.as_micros_i64(),
            total_frames,
            width: 640,
            height: 360,
            fps,
            theme: MediaThemePreset::Obsidian,
            transparent_background: scene == MediaSceneKind::TransparencyAlpha,
            capture_method: MediaCaptureMethod::SceneSync,
            cache: &cache,
            overlays: ovs,
            patch: None,
            script_driven: false,
            time_warp: &[],
        };
        let mut buf = Vec::new();
        render_cached_frame(w, &frame_spec, &mut buf)?;
        Ok(buf)
    };

    // 1. Repeated identical timestamp (frame 12 twice)
    let f12_a = render_at(
        &mut worker,
        &mut clock,
        12,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let f12_b = render_at(
        &mut worker,
        &mut clock,
        12,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let rep_diff = max_channel_diff(&f12_a, &f12_b);
    let rep_exact = rep_diff == 0;

    // 2. Forward & backward seek (0 -> 24 -> 7 -> 0 -> 24)
    let f0_first = render_at(
        &mut worker,
        &mut clock,
        0,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let f24_first = render_at(
        &mut worker,
        &mut clock,
        24,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let _f7 = render_at(
        &mut worker,
        &mut clock,
        7,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let f0_back = render_at(
        &mut worker,
        &mut clock,
        0,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let f24_fwd = render_at(
        &mut worker,
        &mut clock,
        24,
        MediaSceneKind::AcgGlobe,
        &overlays,
    )?;
    let seek_diff =
        max_channel_diff(&f0_first, &f0_back).max(max_channel_diff(&f24_first, &f24_fwd));
    let seek_exact = seek_diff == 0;

    // 3. Live overlay edit without restarting worker
    let ov_before = render_at(
        &mut worker,
        &mut clock,
        10,
        MediaSceneKind::OverlaysDemo,
        &overlays,
    )?;
    overlays[0].text = "LIVE MODIFIED OVERLAY TEXT".to_string();
    let ov_after = render_at(
        &mut worker,
        &mut clock,
        10,
        MediaSceneKind::OverlaysDemo,
        &overlays,
    )?;
    let ov_changed = max_channel_diff(&ov_before, &ov_after) > 0;
    let _ov_seek_away = render_at(
        &mut worker,
        &mut clock,
        20,
        MediaSceneKind::OverlaysDemo,
        &overlays,
    )?;
    let ov_after_seek_back = render_at(
        &mut worker,
        &mut clock,
        10,
        MediaSceneKind::OverlaysDemo,
        &overlays,
    )?;
    let ov_preserved = max_channel_diff(&ov_after, &ov_after_seek_back) == 0;

    // 4. Raw alpha & FFmpeg alpha MOV encode + decode round-trip check
    let alpha_buf = render_at(
        &mut worker,
        &mut clock,
        0,
        MediaSceneKind::TransparencyAlpha,
        &[],
    )?;
    let alpha_info = inspect_alpha(&alpha_buf);
    let raw_alpha_preserved = alpha_info.has_fully_transparent_pixels
        && alpha_info.has_translucent_pixels
        && alpha_info.has_opaque_pixels;

    let ffmpeg_bin = resolve_ffmpeg_bin();
    let alpha_mov =
        std::env::temp_dir().join(format!("parabola_alpha_check_{}.mov", std::process::id()));
    let mov_sink = FfmpegVideoSink::spawn_with_bin(
        &ffmpeg_bin,
        640,
        360,
        fps,
        0.5,
        VideoOutputFormat::MovAlphaQtrle,
        &AudioTrackSpec::None,
        &alpha_mov.to_string_lossy(),
    )?;
    mov_sink.submit_filled(alpha_buf)?;
    let _ = mov_sink.finish()?;

    let decoded_alpha = Command::new(&ffmpeg_bin)
        .args([
            "-v",
            "error",
            "-i",
            &alpha_mov.to_string_lossy(),
            "-vframes",
            "1",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgba",
            "pipe:1",
        ])
        .output()
        .map_err(|e| format!("Decode alpha mov via ffmpeg: {e}"))?;
    let _ = fs::remove_file(&alpha_mov);
    let dec_alpha_summary = inspect_alpha(&decoded_alpha.stdout);
    let ffmpeg_alpha_roundtrip_verified = decoded_alpha.status.success()
        && dec_alpha_summary.has_fully_transparent_pixels
        && dec_alpha_summary.has_translucent_pixels
        && dec_alpha_summary.has_opaque_pixels;

    // 5. Forced FFmpeg failure produces clean error record
    let bad_sink_err = match FfmpegVideoSink::spawn_with_bin(
        "/nonexistent/parabola_missing_ffmpeg_binary",
        640,
        360,
        fps,
        0.5,
        VideoOutputFormat::Mp4H264,
        &AudioTrackSpec::None,
        "/tmp/should_not_exist.mp4",
    ) {
        Ok(s) => {
            let _ = s.finish();
            None
        }
        Err(e) => {
            let ctx = ExecCtx::root(OperationType::Other("MediaFfmpegFailureTest"));
            ctx.record(Status::Error(e.clone()));
            Some(e)
        }
    };

    // 6. Worker crash/surface loss detection + clean respawn recovery
    worker.force_kill();
    let failed_after_kill = render_at(
        &mut worker,
        &mut clock,
        1,
        MediaSceneKind::StandardChart,
        &[],
    )
    .is_err();
    drop(worker);
    let mut recovered_worker = FlutterRenderWorker::spawn(surface_mode)?;
    recovered_worker.init_static_scene(&static_wire)?;
    let recovered_ok = render_at(
        &mut recovered_worker,
        &mut clock,
        12,
        MediaSceneKind::AcgGlobe,
        &initial_overlays,
    )
    .map(|b| {
        max_channel_diff(&f12_a, &b)
            <= if surface_mode == RenderSurfaceMode::HeadlessOffscreen {
                0
            } else {
                2
            }
    })
    .unwrap_or(false);

    Ok(MediaDeterminismSuiteResult {
        surface: surface_mode,
        repeated_timestamp_exact_match: rep_exact,
        repeated_timestamp_max_channel_diff: rep_diff,
        forward_backward_seek_exact_match: seek_exact,
        forward_backward_seek_max_channel_diff: seek_diff,
        live_overlay_edit_changed_pixels: ov_changed,
        live_overlay_edit_preserved_after_seek: ov_preserved,
        raw_alpha_preserved,
        ffmpeg_alpha_roundtrip_verified,
        forced_ffmpeg_failure_captured: bad_sink_err.is_some(),
        forced_ffmpeg_error: bad_sink_err.unwrap_or_default(),
        worker_loss_recovered: failed_after_kill && recovered_ok,
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// 10. Live Preview Session Registry for Intent Bus Control (§8)
// ─────────────────────────────────────────────────────────────────────────────

struct ActiveMediaSession {
    session_id: String,
    clock: VirtualMediaClock,
    config: MediaSessionConfig,
    patch: MediaScenePatch,
    overlays: Vec<MediaOverlaySpec>,
    cache: EphemerisTimelineCache,
    worker: FlutterRenderWorker,
}

static MEDIA_SESSIONS: LazyLock<Mutex<HashMap<String, ActiveMediaSession>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));
static NEXT_SESSION_SEQ: AtomicU64 = AtomicU64::new(1);

impl ActiveMediaSession {
    fn snapshot(&self) -> MediaSessionSnapshot {
        MediaSessionSnapshot {
            session_id: self.session_id.clone(),
            clock_frame_index: self.clock.frame_index(),
            clock_time_sec: self.clock.now().as_secs_f64(),
            fps: self.clock.frame_rate(),
            paused: self.clock.is_paused(),
            scene: self.patch.scene.unwrap_or(self.config.scene),
            width: self.patch.width.unwrap_or(self.config.width),
            height: self.patch.height.unwrap_or(self.config.height),
            overlay_count: self.overlays.len(),
            ephemeris_compute_ms: self.cache.ephemeris_compute_ms,
        }
    }

    fn render_current_frame(&mut self) -> Result<MediaFrameResult, String> {
        let t0 = Instant::now();
        let total_frames =
            ((self.config.duration_sec * self.clock.frame_rate().fps_f64()).round() as u64).max(1);
        let fidx = self.clock.frame_index();
        let ts = self.clock.now();
        let width = self.patch.width.unwrap_or(self.config.width);
        let height = self.patch.height.unwrap_or(self.config.height);
        let frame_spec = FrameRenderSpec {
            scene: self.patch.scene.unwrap_or(self.config.scene),
            frame_index: fidx,
            time_sec: ts.as_secs_f64(),
            timestamp_us: ts.as_micros_i64(),
            total_frames,
            width,
            height,
            fps: self.clock.frame_rate(),
            theme: self.patch.theme.unwrap_or(MediaThemePreset::Obsidian),
            transparent_background: self
                .patch
                .transparent_background
                .unwrap_or(self.config.transparent_background),
            capture_method: MediaCaptureMethod::SceneSync,
            cache: &self.cache,
            overlays: &self.overlays,
            patch: Some(&self.patch),
            script_driven: false,
            time_warp: &[],
        };
        let mut buf = Vec::new();
        let hdr = render_cached_frame(&mut self.worker, &frame_spec, &mut buf)?;
        let hash = blake3::hash(&buf[..hdr.byte_len]).to_hex().to_string();

        Ok(MediaFrameResult {
            session_id: self.session_id.clone(),
            frame_index: fidx,
            timestamp_sec: ts.as_secs_f64(),
            width,
            height,
            frame_hash: hash,
            layout_paint_ms: hdr.layout_paint_us as f64 / 1000.0,
            raster_ms: hdr.raster_us as f64 / 1000.0,
            readback_ms: hdr.readback_us as f64 / 1000.0,
            total_roundtrip_ms: t0.elapsed().as_secs_f64() * 1000.0,
            overlay_count: self.overlays.len(),
        })
    }
}

pub fn start_media_session(config: MediaSessionConfig) -> Result<MediaSessionSnapshot, String> {
    let fps = FrameRate::new(config.fps.num, config.fps.den)?;
    let cache = EphemerisTimelineCache::precompute(
        config.jd_start_ut,
        config.jd_span_days,
        config.lat,
        config.lon,
        "W",
        true,
    )?;
    let mut worker = FlutterRenderWorker::spawn(config.surface)?;
    let static_wire = cache.to_wire_static_data(1, "PARABOLA LIVE PRODUCTION");
    worker.init_static_scene(&static_wire)?;

    let session_id = format!("media_{}", NEXT_SESSION_SEQ.fetch_add(1, Ordering::Relaxed));
    let overlays = if config.overlays.is_empty() && config.scene == MediaSceneKind::OverlaysDemo {
        default_demo_overlays()
    } else {
        config.overlays.clone()
    };

    let session = ActiveMediaSession {
        session_id: session_id.clone(),
        clock: VirtualMediaClock::new(fps),
        config,
        patch: MediaScenePatch::default(),
        overlays,
        cache,
        worker,
    };
    let snap = session.snapshot();
    MEDIA_SESSIONS
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(session_id, session);
    Ok(snap)
}

fn with_session<T>(
    session_id: &str,
    f: impl FnOnce(&mut ActiveMediaSession) -> Result<T, String>,
) -> Result<T, String> {
    let mut map = MEDIA_SESSIONS.lock().unwrap_or_else(|e| e.into_inner());
    let sess = map
        .get_mut(session_id)
        .ok_or_else(|| format!("Media session '{session_id}' not found"))?;
    f(sess)
}

pub fn step_media_clock_and_render(
    session_id: &str,
    frames: i64,
) -> Result<MediaFrameResult, String> {
    with_session(session_id, |s| {
        s.clock.step_frames(frames);
        s.render_current_frame()
    })
}

pub fn seek_media_clock_and_render(
    session_id: &str,
    timestamp_sec: Option<f64>,
    frame_index: Option<u64>,
) -> Result<MediaFrameResult, String> {
    with_session(session_id, |s| {
        if let Some(fi) = frame_index {
            s.clock.seek_frame(fi);
        } else if let Some(ts) = timestamp_sec {
            s.clock.seek_time(MediaTime::from_seconds(ts));
        }
        s.render_current_frame()
    })
}

pub fn set_media_playback_state(
    session_id: &str,
    paused: bool,
    frame_rate: Option<FrameRate>,
) -> Result<MediaSessionSnapshot, String> {
    with_session(session_id, |s| {
        if paused {
            s.clock.pause();
        } else {
            s.clock.resume();
        }
        if let Some(fps) = frame_rate {
            FrameRate::new(fps.num, fps.den)?;
            s.clock.set_frame_rate(fps);
        }
        Ok(s.snapshot())
    })
}

pub fn upsert_media_overlay(
    session_id: &str,
    overlay: MediaOverlaySpec,
) -> Result<MediaFrameResult, String> {
    with_session(session_id, |s| {
        if let Some(existing) = s.overlays.iter_mut().find(|o| o.id == overlay.id) {
            *existing = overlay;
        } else {
            s.overlays.push(overlay);
        }
        s.render_current_frame()
    })
}

pub fn remove_media_overlay(
    session_id: &str,
    overlay_id: &str,
) -> Result<MediaFrameResult, String> {
    with_session(session_id, |s| {
        s.overlays.retain(|o| o.id != overlay_id);
        s.render_current_frame()
    })
}

pub fn update_media_scene(
    session_id: &str,
    patch: MediaScenePatch,
) -> Result<MediaFrameResult, String> {
    with_session(session_id, |s| {
        s.patch.scene = patch.scene.or(s.patch.scene);
        s.patch.width = patch.width.or(s.patch.width);
        s.patch.height = patch.height.or(s.patch.height);
        s.patch.theme = patch.theme.or(s.patch.theme);
        s.patch.transparent_background = patch
            .transparent_background
            .or(s.patch.transparent_background);
        s.patch.globe_lon_offset_deg = patch.globe_lon_offset_deg.or(s.patch.globe_lon_offset_deg);
        s.patch.globe_zoom_override = patch.globe_zoom_override.or(s.patch.globe_zoom_override);
        s.patch.acg2d_blend_override = patch.acg2d_blend_override.or(s.patch.acg2d_blend_override);
        s.patch.highlighted_planet_index = patch
            .highlighted_planet_index
            .or(s.patch.highlighted_planet_index);
        s.render_current_frame()
    })
}

pub fn stop_media_session(session_id: &str) -> Result<MediaSessionSnapshot, String> {
    let mut map = MEDIA_SESSIONS.lock().unwrap_or_else(|e| e.into_inner());
    let sess = map
        .remove(session_id)
        .ok_or_else(|| format!("Media session '{session_id}' not found"))?;
    Ok(sess.snapshot())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn virtual_media_clock_exact_timestamps_seek_pause_and_fps_switch() {
        let fps30 = FrameRate::new(30, 1).unwrap();
        let mut clock = VirtualMediaClock::new(fps30);

        assert!((clock.now().as_secs_f64() - 0.0).abs() < 1e-9);
        clock.seek_frame(1);
        assert!((clock.now().as_secs_f64() - (1.0 / 30.0)).abs() < 1e-9);
        clock.seek_frame(2);
        assert!((clock.now().as_secs_f64() - (2.0 / 30.0)).abs() < 1e-9);
        clock.seek_frame(900);
        assert!((clock.now().as_secs_f64() - 30.0).abs() < 1e-9);
        clock.seek_frame(1799);
        assert!((clock.now().as_secs_f64() - (1799.0 / 30.0)).abs() < 1e-9);

        clock.pause();
        assert!(clock.is_paused());
        let ts_paused = clock.tick_frame();
        assert_eq!(clock.now(), ts_paused);
        assert_eq!(clock.frame_index(), 1799);

        clock.resume();
        clock.step_frames(-899);
        assert_eq!(clock.frame_index(), 900);
        assert!((clock.now().as_secs_f64() - 30.0).abs() < 1e-9);

        clock.set_frame_rate(FrameRate::new(60, 1).unwrap());
        assert_eq!(clock.frame_index(), 1800);
        assert!((clock.now().as_secs_f64() - 30.0).abs() < 1e-9);
    }

    #[test]
    fn ephemeris_timeline_cache_precomputes_and_interpolates_without_c_calls() {
        // Choose Spring Equinox 2026 window where Sun wraps ~359° -> ~1° cleanly across 0° Aries
        let cache =
            EphemerisTimelineCache::precompute(2461119.5, 4.0, 40.7128, -74.0060, "W", true)
                .expect("precompute should succeed");
        assert!(cache.anchors.len() >= 2);
        assert!(!cache.acg_map.curves.is_empty());

        let (jd_mid, planets_mid, aspects_mid) = cache.evaluate_at_progress(0.5);
        assert!((jd_mid - 2461121.5).abs() < 1e-9);
        assert!(!planets_mid.is_empty());
        assert!(!aspects_mid.is_empty());

        // Sun at 0.5 progress must be near 0° Aries / 360°, not near 180° Libra!
        let sun = planets_mid
            .iter()
            .find(|p| p.name == "Sun")
            .expect("Sun present");
        assert!(
            sun.lon < 5.0 || sun.lon > 355.0,
            "Shortest-arc interpolation must preserve 0° Aries crossing, got {}",
            sun.lon
        );
    }

    #[test]
    fn pure_rust_sine_wav_generates_valid_riff_pcm16_header_and_samples() {
        let wav = build_sine_wav_bytes(432.0, 0.25);
        // 44-byte RIFF/WAVE header + 0.25 s * 48,000 Hz * 2 bytes/sample = 44 + 24,000
        assert_eq!(wav.len(), 44 + 24_000);
        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(
            u32::from_le_bytes(wav[4..8].try_into().unwrap()),
            36 + 24_000
        );
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(&wav[12..16], b"fmt ");
        assert_eq!(u16::from_le_bytes(wav[20..22].try_into().unwrap()), 1); // PCM
        assert_eq!(u16::from_le_bytes(wav[22..24].try_into().unwrap()), 1); // mono
        assert_eq!(u32::from_le_bytes(wav[24..28].try_into().unwrap()), 48_000);
        assert_eq!(&wav[36..40], b"data");
        assert_eq!(u32::from_le_bytes(wav[40..44].try_into().unwrap()), 24_000);

        // Verify waveform actually oscillates (both positive and negative non-zero samples)
        let mut min_s = i16::MAX;
        let mut max_s = i16::MIN;
        for chunk in wav[44..].chunks_exact(2) {
            let s = i16::from_le_bytes([chunk[0], chunk[1]]);
            min_s = min_s.min(s);
            max_s = max_s.max(s);
        }
        assert!(
            max_s > 4000 && min_s < -4000,
            "Expected ~8192 amplitude, got [{min_s}, {max_s}]"
        );
    }
}
