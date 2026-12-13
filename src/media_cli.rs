//! CLI handlers for `parabola media ...` driving PARABOLA's internal
//! headless rendering & video production pipeline via the Aphelion Intent Bus.

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err as err_fatal};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::media_production::{
    AudioTrackSpec, FrameRate, MediaBenchmarkOptions, MediaCaptureMethod, MediaOverlaySpec,
    MediaProductionSpec, MediaSceneKind, MediaSessionConfig, OverlayAnimationKind,
    RenderSurfaceMode, VideoOutputFormat,
};

#[derive(Args, Debug, Clone)]
pub struct MediaArgs {
    #[command(subcommand)]
    pub action: MediaSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum MediaSubcommand {
    /// Inspect FFmpeg encoders, Flutter release bundle, headless flutter_tester & GPU sysfs telemetry
    Probe {
        #[arg(long)]
        json: bool,
    },
    /// Render a deterministic production scene directly through PARABOLA's Flutter UI & stream to FFmpeg
    Render {
        /// Scene key: standard_chart|animated_chart|overlays|acg_globe|combined|transparent
        #[arg(long, default_value = "acg_globe")]
        scene: String,
        /// Output media file path (.mp4, .mov, or .webm)
        #[arg(long)]
        output: String,
        /// Output pixel width
        #[arg(long, default_value_t = 1280)]
        width: u32,
        /// Output pixel height
        #[arg(long, default_value_t = 720)]
        height: u32,
        /// Frame rate (frames per second)
        #[arg(long, default_value_t = 30)]
        fps: u32,
        /// Duration in seconds
        #[arg(long, default_value_t = 2.0)]
        duration: f64,
        /// Ephemeris span in days across the timeline
        #[arg(long, default_value_t = 14.0)]
        span_days: f64,
        /// Surface mode: invisible|offscreen|visible
        #[arg(long, default_value = "invisible")]
        surface: String,
        /// Capture method: scene_sync|repaint_boundary
        #[arg(long, default_value = "scene_sync")]
        capture: String,
        /// Enable transparent RGBA background
        #[arg(long)]
        transparent: bool,
        /// Optional synthesized audio sine tone frequency in Hz (e.g. 432)
        #[arg(long)]
        audio_sine: Option<f64>,
        #[arg(long)]
        json: bool,
    },
    /// Run the repeatable multi-scene, multi-resolution, multi-surface feasibility benchmark suite
    Benchmark {
        /// Comma-separated tests (a..f or scene names)
        #[arg(long, default_value = "a,b,c,d,e,f")]
        tests: String,
        /// Comma-separated WxH resolutions (e.g. 1280x720,1920x1080)
        #[arg(long, default_value = "1280x720,1920x1080")]
        resolutions: String,
        /// Comma-separated FPS values (e.g. 30,60)
        #[arg(long, default_value = "30,60")]
        fps: String,
        /// Comma-separated surfaces: invisible,offscreen,visible
        #[arg(long, default_value = "invisible,offscreen,visible")]
        surfaces: String,
        /// Comma-separated capture methods: scene_sync,repaint_boundary
        #[arg(long, default_value = "scene_sync,repaint_boundary")]
        captures: String,
        /// Frames rendered per benchmark configuration
        #[arg(long, default_value_t = 30)]
        frames: u64,
        /// Encode benchmark output streams through FFmpeg (adds encode timing metrics)
        #[arg(long)]
        encode: bool,
        #[arg(long)]
        json: bool,
    },
    /// Demonstrate live overlay addition/modification/seek/pause during an active production session
    LiveDemo {
        /// Optional output MP4 showcasing final edited overlay
        #[arg(long)]
        output: Option<String>,
        /// Surface mode: invisible|offscreen|visible
        #[arg(long, default_value = "invisible")]
        surface: String,
        #[arg(long)]
        json: bool,
    },
    /// Run determinism, forward/backward seek, alpha round-trip, FFmpeg error & worker recovery tests
    DeterminismCheck {
        /// Surface mode: invisible|offscreen|visible
        #[arg(long)]
        surface: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

fn parse_resolutions(raw: &str) -> Result<Vec<(u32, u32)>, String> {
    let mut out = Vec::new();
    for tok in raw.split(',').map(str::trim).filter(|s| !s.is_empty()) {
        let (w_s, h_s) = tok
            .split_once(['x', 'X'])
            .ok_or_else(|| format!("Invalid resolution '{tok}'; expected WxH"))?;
        let w: u32 = w_s.trim().parse().map_err(|_| format!("Invalid width in '{tok}'"))?;
        let h: u32 = h_s.trim().parse().map_err(|_| format!("Invalid height in '{tok}'"))?;
        out.push((w, h));
    }
    Ok(out)
}

pub fn handle_media_cli(args: MediaArgs) -> RecoveryResult<()> {
    match args.action {
        MediaSubcommand::Probe { json } => {
            let res = dispatch_intent_traced(&Command::ProbeMediaCapabilities);
            match res {
                CommandResult::MediaCapabilities { report } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&report).unwrap_or_default());
                    } else {
                        println!("=== PARABOLA Media Pipeline Capabilities ===");
                        println!(
                            "  FFmpeg       : {} ({})",
                            report.ffmpeg_path.as_deref().unwrap_or("MISSING"),
                            report.ffmpeg_version.as_deref().unwrap_or("n/a")
                        );
                        if let Some(bytes) = report.ffmpeg_binary_bytes {
                            println!("  FFmpeg Size  : {:.2} MiB ({} bytes)", bytes as f64 / (1024.0 * 1024.0), bytes);
                        }
                        println!(
                            "  Minimal Prof.: zero_libav_rust={}, pure_rust_wav={}, alpha_codec={}",
                            report.minimal_ffmpeg_profile.zero_libav_rust_linkage,
                            report.minimal_ffmpeg_profile.pure_rust_wav_audio,
                            report.minimal_ffmpeg_profile.primary_alpha_codec
                        );
                        println!(
                            "  FFprobe      : {}",
                            report.ffprobe_path.as_deref().unwrap_or("MISSING")
                        );
                        println!(
                            "  Flutter Bundle: {} (exists={})",
                            report.release_bundle_path, report.release_bundle_exists
                        );
                        println!(
                            "  flutter_tester: {}",
                            report.flutter_tester_path.as_deref().unwrap_or("MISSING")
                        );
                        println!(
                            "  Display Env  : DISPLAY={:?} WAYLAND_DISPLAY={:?} XDG_SESSION_TYPE={:?}",
                            report.display_env, report.wayland_display_env, report.xdg_session_type
                        );
                        println!(
                            "  Surfaces     : InvisibleWindow={} | HeadlessOffscreen={}",
                            report.invisible_window_supported, report.headless_offscreen_supported
                        );
                        println!(
                            "  Alpha Encoders: {}",
                            report.alpha_encoders_available.join(", ")
                        );
                        println!(
                            "  GPU Sysfs    : {}",
                            if report.gpu_busy_sysfs_paths.is_empty() {
                                "Unavailable (no /sys/class/drm/*/device/gpu_busy_percent)".to_string()
                            } else {
                                report.gpu_busy_sysfs_paths.join(", ")
                            }
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => err_fatal(reason),
                other => err_fatal(format!("Unexpected Probe result: {other:?}")),
            }
        }

        MediaSubcommand::Render {
            scene,
            output,
            width,
            height,
            fps,
            duration,
            span_days,
            surface,
            capture,
            transparent,
            audio_sine,
            json,
        } => {
            let scene_kind = match MediaSceneKind::parse_loose(&scene) {
                Ok(v) => v,
                Err(e) => return err_fatal(e),
            };
            let surf = match RenderSurfaceMode::parse_loose(&surface) {
                Ok(v) => v,
                Err(e) => return err_fatal(e),
            };
            let cap = match MediaCaptureMethod::parse_loose(&capture) {
                Ok(v) => v,
                Err(e) => return err_fatal(e),
            };
            let rate = match FrameRate::new(fps, 1) {
                Ok(r) => r,
                Err(e) => return err_fatal(e),
            };
            let transparent_bg = transparent || scene_kind == MediaSceneKind::TransparencyAlpha;
            let fmt = VideoOutputFormat::infer_from_path(&output, transparent_bg);
            let spec = MediaProductionSpec {
                scene: scene_kind,
                output_path: output,
                width,
                height,
                fps: rate,
                duration_sec: duration,
                jd_span_days: span_days,
                surface: surf,
                capture_method: cap,
                transparent_background: transparent_bg,
                output_format: Some(fmt),
                audio: audio_sine
                    .map(|hz| AudioTrackSpec::SineTone { frequency_hz: hz })
                    .unwrap_or(AudioTrackSpec::None),
                encode_video: true,
                ..Default::default()
            };
            match dispatch_intent_traced(&Command::RenderMediaProduction { spec }) {
                CommandResult::MediaProduction { result } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&result).unwrap_or_default());
                    } else {
                        let m = &result.metrics;
                        println!("=== Rendered Video Production ({}) ===", m.scene.code());
                        println!("  Output       : {} ({:?}, {} bytes)", result.output_path, result.output_format, m.output_bytes.unwrap_or(0));
                        println!("  Resolution   : {}x{} @ {} fps | {} frames ({:.2}s intended)", m.width, m.height, m.fps.num, m.frames_rendered, m.intended_duration_sec);
                        println!("  Surface/Cap  : {:?} / {:?}", m.surface, m.capture_method);
                        println!("  Throughput   : {:.2} ms total | {:.2} render FPS | {:.2}x real-time", m.total_render_ms, m.render_fps, m.production_speed_x);
                        println!("  Frame Times  : avg={:.2}ms p50={:.2}ms p95={:.2}ms p99={:.2}ms", m.avg_frame_ms, m.p50_frame_ms, m.p95_frame_ms, m.p99_frame_ms);
                        println!("  Stage Split  : layout+paint={:.2}ms raster={:.2}ms readback={:.2}ms eph={:.2}ms enc={:.2}ms", m.avg_layout_paint_ms, m.avg_raster_ms, m.avg_readback_ms, m.ephemeris_compute_ms, m.encode_time_ms);
                        println!("  Resources    : cpu={:.1}% peak_rss={:.1} MB sync_stalls={} gpu={:?}", m.cpu_utilization_pct, m.peak_memory_mb, m.sync_stalls, m.gpu_utilization_pct);
                        if let Some(a) = &m.alpha_verified {
                            println!("  Alpha Check  : corner_alpha={} transparent={} translucent={} opaque={}", a.corner_alpha, a.has_fully_transparent_pixels, a.has_translucent_pixels, a.has_opaque_pixels);
                        }
                        println!("  Hashes       : first={} last={}", &result.first_frame_hash[..16], &result.last_frame_hash[..16]);
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => err_fatal(reason),
                other => err_fatal(format!("Unexpected Render result: {other:?}")),
            }
        }

        MediaSubcommand::Benchmark {
            tests,
            resolutions,
            fps,
            surfaces,
            captures,
            frames,
            encode,
            json,
        } => {
            let mut test_vec = Vec::new();
            for t in tests.split(',').map(str::trim).filter(|s| !s.is_empty()) {
                match MediaSceneKind::parse_loose(t) {
                    Ok(v) => test_vec.push(v),
                    Err(e) => return err_fatal(e),
                }
            }
            let res_vec = match parse_resolutions(&resolutions) {
                Ok(v) => v,
                Err(e) => return err_fatal(e),
            };
            let mut fps_vec = Vec::new();
            for f in fps.split(',').map(str::trim).filter(|s| !s.is_empty()) {
                match f.parse::<u32>() {
                    Ok(v) if v > 0 => fps_vec.push(v),
                    _ => return err_fatal(format!("Invalid FPS '{f}'")),
                }
            }
            let mut surf_vec = Vec::new();
            for s in surfaces.split(',').map(str::trim).filter(|x| !x.is_empty()) {
                match RenderSurfaceMode::parse_loose(s) {
                    Ok(v) => surf_vec.push(v),
                    Err(e) => return err_fatal(e),
                }
            }
            let mut cap_vec = Vec::new();
            for c in captures.split(',').map(str::trim).filter(|x| !x.is_empty()) {
                match MediaCaptureMethod::parse_loose(c) {
                    Ok(v) => cap_vec.push(v),
                    Err(e) => return err_fatal(e),
                }
            }
            let options = MediaBenchmarkOptions {
                tests: test_vec,
                resolutions: res_vec,
                fps_list: fps_vec,
                surfaces: surf_vec,
                capture_methods: cap_vec,
                frames_per_run: frames,
                encode_video: encode,
            };
            match dispatch_intent_traced(&Command::RunMediaFeasibilitySuite { options }) {
                CommandResult::MediaFeasibilitySuite { suite } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&suite).unwrap_or_default());
                    } else {
                        println!("=== PARABOLA Headless Media Benchmark Matrix ===");
                        println!("\n--- VSync Throttling Probes ---");
                        for p in &suite.vsync_probe_results {
                            println!(
                                "  {:<18} frames={} vsync_stalls={} avg_ms={:.2}",
                                format!("{:?}", p.surface),
                                p.frames_probed,
                                p.vsync_stalls,
                                p.avg_frame_ms
                            );
                        }
                        println!(
                            "\n--- Benchmark Runs ({}) ---\n  {:<26} {:<18} {:<20} {:>9} {:>4} {:>7} {:>6} {:>7} {:>7} {:>7} {:>7} {:>6} {:>7} {:>7}",
                            suite.runs.len(),
                            "Scene",
                            "Surface",
                            "Capture",
                            "Res",
                            "FPS",
                            "RFPS",
                            "SpeedX",
                            "AvgMs",
                            "P50Ms",
                            "P95Ms",
                            "P99Ms",
                            "EphMs",
                            "Cpu%",
                            "RssMB"
                        );
                        for r in &suite.runs {
                            println!(
                                "  {:<26} {:<18} {:<20} {:>9} {:>4} {:>7.1} {:>5.2}x {:>7.2} {:>7.2} {:>7.2} {:>7.2} {:>6.1} {:>6.1}% {:>7.1}",
                                r.scene.code(),
                                format!("{:?}", r.surface),
                                format!("{:?}", r.capture_method),
                                format!("{}x{}", r.width, r.height),
                                r.fps.num,
                                r.render_fps,
                                r.production_speed_x,
                                r.avg_frame_ms,
                                r.p50_frame_ms,
                                r.p95_frame_ms,
                                r.p99_frame_ms,
                                r.ephemeris_compute_ms,
                                r.cpu_utilization_pct,
                                r.peak_memory_mb
                            );
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => err_fatal(reason),
                other => err_fatal(format!("Unexpected Benchmark result: {other:?}")),
            }
        }

        MediaSubcommand::LiveDemo {
            output,
            surface,
            json,
        } => {
            let surf = match RenderSurfaceMode::parse_loose(&surface) {
                Ok(v) => v,
                Err(e) => return err_fatal(e),
            };
            let start_res = dispatch_intent_traced(&Command::StartMediaSession {
                config: MediaSessionConfig {
                    scene: MediaSceneKind::OverlaysDemo,
                    surface: surf,
                    ..Default::default()
                },
            });
            let sid = match start_res {
                CommandResult::MediaSession { snapshot } => snapshot.session_id,
                CommandResult::Error { reason } => return err_fatal(reason),
                other => return err_fatal(format!("Unexpected StartMediaSession: {other:?}")),
            };

            let step_before = dispatch_intent_traced(&Command::SeekMediaClock {
                session_id: sid.clone(),
                timestamp_sec: None,
                frame_index: Some(12),
            });
            let hash_before = match step_before {
                CommandResult::MediaFrame { frame } => frame.frame_hash,
                CommandResult::Error { reason } => {
                    let _ = dispatch_intent_traced(&Command::StopMediaSession { session_id: sid });
                    return err_fatal(reason);
                }
                other => {
                    let _ = dispatch_intent_traced(&Command::StopMediaSession { session_id: sid });
                    return err_fatal(format!("Unexpected SeekMediaClock: {other:?}"));
                }
            };

            let modified_overlay = MediaOverlaySpec {
                id: "live_dynamic_popup".to_string(),
                text: "♃ JUPITER RETURN LIVE EDIT".to_string(),
                subtitle: "Modified mid-preview without restart".to_string(),
                x_norm: 0.08,
                y_norm: 0.16,
                width_norm: 0.48,
                font_size: 20.0,
                font_weight: 800,
                text_color_argb: 0xFFF3C969,
                bg_color_argb: 0xE60A101B,
                border_color_argb: 0xFFF3C969,
                opacity: 1.0,
                z_index: 9,
                start_sec: 0.0,
                end_sec: 60.0,
                entry_duration_sec: 0.05,
                exit_duration_sec: 0.05,
                animation: OverlayAnimationKind::ScalePop,
                kind: Default::default(),
                anchor: None,
                anchor_b: None,
                fields: Vec::new(),
            };

            let upsert_res = dispatch_intent_traced(&Command::UpsertMediaOverlay {
                session_id: sid.clone(),
                overlay: modified_overlay.clone(),
            });
            let (hash_after, roundtrip_ms) = match upsert_res {
                CommandResult::MediaFrame { frame } => (frame.frame_hash, frame.total_roundtrip_ms),
                CommandResult::Error { reason } => {
                    let _ = dispatch_intent_traced(&Command::StopMediaSession { session_id: sid });
                    return err_fatal(reason);
                }
                other => {
                    let _ = dispatch_intent_traced(&Command::StopMediaSession { session_id: sid });
                    return err_fatal(format!("Unexpected UpsertMediaOverlay: {other:?}"));
                }
            };

            let _pause = dispatch_intent_traced(&Command::SetMediaPlaybackState {
                session_id: sid.clone(),
                paused: true,
                frame_rate: None,
            });
            let _step = dispatch_intent_traced(&Command::StepMediaClock {
                session_id: sid.clone(),
                frames: 3,
            });
            let _resume = dispatch_intent_traced(&Command::SetMediaPlaybackState {
                session_id: sid.clone(),
                paused: false,
                frame_rate: None,
            });
            let seek_back = dispatch_intent_traced(&Command::SeekMediaClock {
                session_id: sid.clone(),
                timestamp_sec: None,
                frame_index: Some(12),
            });
            let hash_seek_back = match seek_back {
                CommandResult::MediaFrame { frame } => frame.frame_hash,
                _ => String::new(),
            };
            let _ = dispatch_intent_traced(&Command::StopMediaSession {
                session_id: sid.clone(),
            });

            let rendered_video = if let Some(out_path) = output {
                let spec = MediaProductionSpec {
                    scene: MediaSceneKind::OverlaysDemo,
                    output_path: out_path,
                    surface: surf,
                    duration_sec: 2.0,
                    overlays: vec![modified_overlay],
                    encode_video: true,
                    ..Default::default()
                };
                match dispatch_intent_traced(&Command::RenderMediaProduction { spec }) {
                    CommandResult::MediaProduction { result } => Some(result),
                    CommandResult::Error { reason } => return err_fatal(reason),
                    _ => None,
                }
            } else {
                None
            };

            let report = serde_json::json!({
                "sessionId": sid,
                "surface": surf,
                "hashBeforeEdit": hash_before,
                "hashAfterLiveEdit": hash_after,
                "hashAfterSeekBackToSameFrame": hash_seek_back,
                "liveEditChangedPixels": hash_before != hash_after,
                "deterministicAfterSeekBack": hash_after == hash_seek_back,
                "liveUpdateRoundtripMs": roundtrip_ms,
                "exportedDemoVideo": rendered_video,
            });
            if json {
                println!("{}", serde_json::to_string_pretty(&report).unwrap_or_default());
            } else {
                println!("=== PARABOLA Live Preview & Overlay Modification Demo ===");
                println!("  Session ID            : {sid} ({surf:?})");
                println!("  Frame 12 Before Edit  : {}", &hash_before[..16]);
                println!("  Frame 12 After Edit   : {} (changed={})", &hash_after[..16], hash_before != hash_after);
                println!("  Seek Back to Frame 12 : {} (reproducible={})", &hash_seek_back[..16], hash_after == hash_seek_back);
                println!("  Live Edit Latency     : {roundtrip_ms:.2} ms (no restart)");
                if let Some(v) = rendered_video {
                    println!("  Exported Demo MP4     : {} ({} bytes)", v.output_path, v.metrics.output_bytes.unwrap_or(0));
                }
            }
            RecoveryResult::Success(())
        }

        MediaSubcommand::DeterminismCheck { surface, json } => {
            let surf = match surface
                .as_deref()
                .map(RenderSurfaceMode::parse_loose)
                .transpose()
            {
                Ok(v) => v,
                Err(e) => return err_fatal(e),
            };
            match dispatch_intent_traced(&Command::RunMediaDeterminismSuite { surface: surf }) {
                CommandResult::MediaDeterminismSuite { report } => {
                    if json {
                        println!("{}", serde_json::to_string_pretty(&report).unwrap_or_default());
                    } else {
                        println!("=== PARABOLA Media Determinism & Reliability Check ({:?}) ===", report.surface);
                        println!(
                            "  1. Repeated Timestamp  : exact={} max_channel_diff={}",
                            report.repeated_timestamp_exact_match,
                            report.repeated_timestamp_max_channel_diff
                        );
                        println!(
                            "  2. Forward/Back Seek   : exact={} max_channel_diff={}",
                            report.forward_backward_seek_exact_match,
                            report.forward_backward_seek_max_channel_diff
                        );
                        println!(
                            "  3. Live Overlay Edit   : changed={} preserved_after_seek={}",
                            report.live_overlay_edit_changed_pixels,
                            report.live_overlay_edit_preserved_after_seek
                        );
                        println!(
                            "  4. Alpha Preservation  : raw_rgba={} ffmpeg_mov_roundtrip={}",
                            report.raw_alpha_preserved, report.ffmpeg_alpha_roundtrip_verified
                        );
                        println!(
                            "  5. FFmpeg Error Record : captured={} ({})",
                            report.forced_ffmpeg_failure_captured, report.forced_ffmpeg_error
                        );
                        println!(
                            "  6. Worker Loss Recover : recovered={}",
                            report.worker_loss_recovered
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => err_fatal(reason),
                other => err_fatal(format!("Unexpected DeterminismCheck result: {other:?}")),
            }
        }
    }
}
