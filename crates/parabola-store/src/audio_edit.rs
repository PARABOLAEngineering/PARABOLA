//! Non-destructive audio editor engine.
//!
//! The UI keeps a list of [`AudioClip`]s (source file ranges or generated sine
//! tones, with gain/fades/overlays). This module measures sources
//! ([`probe_audio`]) and renders the timeline to a single stereo WAV (or an
//! ffmpeg-encoded file) ([`render_audio`]).
//!
//! WAV decoding and encoding are pure Rust; everything else is delegated to
//! ffmpeg via [`crate::media_production::resolve_ffmpeg_bin`].

use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use serde::{Deserialize, Serialize};

use crate::media_production::resolve_ffmpeg_bin;

const NEEDS_FFMPEG_DECODE: &str = "This file needs ffmpeg to decode; WAV files work without it";
// The whole mix is held in memory as stereo f32 (≈ 1.4 GB per 2 h at 48 kHz).
const MAX_TOTAL_SEC: f64 = 2.0 * 3600.0;
const MIN_RATE: u32 = 8_000;
const MAX_RATE: u32 = 192_000;

fn default_rate() -> u32 {
    48_000
}

// ─────────────────────────────────────────────────────────────────────────────
// Public API types
// ─────────────────────────────────────────────────────────────────────────────

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioInfo {
    pub sample_rate: u32,
    pub channels: u16,
    pub duration_sec: f64,
    /// `buckets` pairs of (min, max) sample values in -1..1 across the whole
    /// file, for drawing a waveform.
    pub peaks: Vec<(f32, f32)>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct AudioClip {
    /// Source file; `None` together with `tone_hz` means a generated sine tone.
    pub path: Option<String>,
    pub tone_hz: Option<f64>,
    /// In-point inside the source (tones: ignored).
    pub start_sec: f64,
    /// Out-point (tones: `start..end` gives the duration).
    pub end_sec: f64,
    pub gain_db: f64,
    pub fade_in_sec: f64,
    pub fade_out_sec: f64,
    /// Mixed on top of the previous material starting at this time on the
    /// timeline instead of appended, when `Some`.
    pub overlay_at_sec: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioProject {
    pub clips: Vec<AudioClip>,
    #[serde(default)]
    pub normalize: bool,
    #[serde(default)]
    pub master_gain_db: f64,
    #[serde(default = "default_rate")]
    pub sample_rate: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioRendered {
    pub path: String,
    pub duration_sec: f64,
    pub bytes: u64,
    pub peak_dbfs: f64,
}

// ─────────────────────────────────────────────────────────────────────────────
// Decoded PCM representation
// ─────────────────────────────────────────────────────────────────────────────

/// Interleaved f32 samples in the source's native channel layout.
struct DecodedAudio {
    sample_rate: u32,
    channels: u16,
    samples: Vec<f32>,
}

impl DecodedAudio {
    fn frames(&self) -> usize {
        let ch = (self.channels as usize).max(1);
        self.samples.len() / ch
    }

    fn duration_sec(&self) -> f64 {
        self.frames() as f64 / self.sample_rate as f64
    }

    /// Downmix/duplicate to stereo and linearly resample to `target_rate`.
    fn to_stereo_at(&self, target_rate: u32) -> Vec<f32> {
        let ch = (self.channels as usize).max(1);
        let n = self.frames();
        let mut stereo: Vec<f32> = Vec::with_capacity(n * 2);
        for i in 0..n {
            let base = i * ch;
            let left = self.samples[base];
            // Mono sources are duplicated to both channels.
            let right = if ch >= 2 { self.samples[base + 1] } else { left };
            stereo.push(left);
            stereo.push(right);
        }
        if target_rate == self.sample_rate || n == 0 {
            return stereo;
        }
        // shortcut: linear resampling; upgrade to a windowed-sinc resampler if quality complaints come in
        let ratio = target_rate as f64 / self.sample_rate as f64;
        let out_frames = ((n as f64) * ratio).round() as usize;
        let mut out = Vec::with_capacity(out_frames * 2);
        for j in 0..out_frames {
            let src = j as f64 / ratio;
            let i0 = src.floor() as usize;
            let frac = (src - i0 as f64) as f32;
            let i0c = i0.min(n - 1);
            let i1 = (i0 + 1).min(n - 1);
            let l = stereo[i0c * 2] * (1.0 - frac) + stereo[i1 * 2] * frac;
            let r = stereo[i0c * 2 + 1] * (1.0 - frac) + stereo[i1 * 2 + 1] * frac;
            out.push(l);
            out.push(r);
        }
        out
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// WAV decoding (pure Rust)
// ─────────────────────────────────────────────────────────────────────────────

fn read_wav_file(path: &str) -> Result<DecodedAudio, String> {
    let bytes = fs::read(path).map_err(|e| format!("Read audio file {path}: {e}"))?;
    if bytes.len() < 12 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return Err("not a RIFF/WAVE file".to_string());
    }

    let mut pos = 12usize;
    // (format code, channels, sample rate, bits per sample)
    let mut fmt: Option<(u16, u16, u32, u16)> = None;
    let mut data: Option<(usize, usize)> = None;

    while pos + 8 <= bytes.len() {
        let id = &bytes[pos..pos + 4];
        let size = u32::from_le_bytes([
            bytes[pos + 4],
            bytes[pos + 5],
            bytes[pos + 6],
            bytes[pos + 7],
        ]) as usize;
        let body_start = pos + 8;
        let declared_end = body_start.saturating_add(size);

        if id == b"fmt " && body_start + 16 <= bytes.len() {
            let mut format = u16::from_le_bytes([bytes[body_start], bytes[body_start + 1]]);
            let channels =
                u16::from_le_bytes([bytes[body_start + 2], bytes[body_start + 3]]);
            let sample_rate = u32::from_le_bytes([
                bytes[body_start + 4],
                bytes[body_start + 5],
                bytes[body_start + 6],
                bytes[body_start + 7],
            ]);
            let bits = u16::from_le_bytes([bytes[body_start + 14], bytes[body_start + 15]]);
            // WAVE_FORMAT_EXTENSIBLE: the real code lives in the SubFormat GUID.
            if format == 0xFFFE && body_start + 26 <= bytes.len() {
                format = u16::from_le_bytes([bytes[body_start + 24], bytes[body_start + 25]]);
            }
            fmt = Some((format, channels, sample_rate, bits));
        } else if id == b"data" {
            data = Some((body_start, declared_end.min(bytes.len())));
        }

        // RIFF chunks are word aligned (odd-sized chunks carry a pad byte).
        let next = declared_end.saturating_add(size & 1);
        if next >= bytes.len() {
            break;
        }
        pos = next;
    }

    let (format, channels, sample_rate, bits) =
        fmt.ok_or_else(|| "WAV file is missing a fmt chunk".to_string())?;
    let (data_start, data_end) =
        data.ok_or_else(|| "WAV file is missing a data chunk".to_string())?;
    if channels == 0 || sample_rate == 0 {
        return Err("WAV file has a zero channel count or sample rate".to_string());
    }

    let data = &bytes[data_start..data_end];
    let mut samples: Vec<f32> = Vec::with_capacity(data.len() / 2);
    match (format, bits) {
        (1, 8) => {
            for &b in data {
                samples.push((b as f32 - 128.0) / 128.0);
            }
        }
        (1, 16) => {
            for c in data.chunks_exact(2) {
                let v = i16::from_le_bytes([c[0], c[1]]);
                samples.push(v as f32 / 32768.0);
            }
        }
        (1, 24) => {
            for c in data.chunks_exact(3) {
                let mut v =
                    (c[0] as i32) | ((c[1] as i32) << 8) | ((c[2] as i32) << 16);
                if v & 0x0080_0000 != 0 {
                    v -= 0x0100_0000;
                }
                samples.push(v as f32 / 8_388_608.0);
            }
        }
        (1, 32) => {
            for c in data.chunks_exact(4) {
                let v = i32::from_le_bytes([c[0], c[1], c[2], c[3]]);
                samples.push(v as f32 / 2_147_483_648.0);
            }
        }
        (3, 32) => {
            for c in data.chunks_exact(4) {
                let v = f32::from_le_bytes([c[0], c[1], c[2], c[3]]);
                samples.push(v);
            }
        }
        _ => {
            return Err(format!(
                "Unsupported WAV encoding (format {format}, {bits} bits)"
            ));
        }
    }

    Ok(DecodedAudio {
        sample_rate,
        channels,
        samples,
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// ffmpeg decoding
// ─────────────────────────────────────────────────────────────────────────────

fn parse_f32le(bytes: &[u8]) -> Vec<f32> {
    let mut out = Vec::with_capacity(bytes.len() / 4);
    for c in bytes.chunks_exact(4) {
        out.push(f32::from_le_bytes([c[0], c[1], c[2], c[3]]));
    }
    out
}

/// Ask ffmpeg to describe the input (it exits non-zero with no output file, but
/// the stream info is printed to stderr) so we can decode at the native rate.
fn ffmpeg_native_meta(path: &str) -> Result<(u32, u16), String> {
    let bin = resolve_ffmpeg_bin();
    let out = Command::new(&bin)
        .args(["-hide_banner", "-i", path])
        .output()
        .map_err(|_| NEEDS_FFMPEG_DECODE.to_string())?;
    let stderr = String::from_utf8_lossy(&out.stderr);
    let mut rate: Option<u32> = None;
    let mut channels = 2u16;
    for line in stderr.lines() {
        if line.contains("Audio:") {
            if let Some(hz_idx) = line.find(" Hz") {
                let prefix = &line[..hz_idx];
                let digits: String = prefix
                    .chars()
                    .rev()
                    .take_while(|c| c.is_ascii_digit() || *c == ' ')
                    .filter(|c| c.is_ascii_digit())
                    .collect::<String>()
                    .chars()
                    .rev()
                    .collect();
                if let Ok(r) = digits.parse::<u32>() {
                    if r > 0 {
                        rate = Some(r);
                    }
                }
            }
            if line.contains("mono") {
                channels = 1;
            } else if line.contains("stereo") {
                channels = 2;
            }
            break;
        }
    }
    Ok((rate.unwrap_or(48_000), channels))
}

/// Decode any ffmpeg-supported format to stereo f32 at `rate`.
fn ffmpeg_decode(path: &str, rate: u32) -> Result<DecodedAudio, String> {
    let bin = resolve_ffmpeg_bin();
    let out = Command::new(&bin)
        .args(["-v", "error", "-i", path, "-f", "f32le", "-ac", "2", "-ar"])
        .arg(rate.to_string())
        .arg("-")
        .output()
        .map_err(|_| NEEDS_FFMPEG_DECODE.to_string())?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr);
        return Err(format!(
            "ffmpeg could not decode '{path}': {}",
            err.trim()
        ));
    }
    Ok(DecodedAudio {
        sample_rate: rate,
        channels: 2,
        samples: parse_f32le(&out.stdout),
    })
}

/// Load a source file as stereo f32 at `rate`, preferring the pure-Rust WAV
/// path and falling back to ffmpeg for everything else.
fn load_source_stereo(path: &str, rate: u32) -> Result<Vec<f32>, String> {
    if !Path::new(path).exists() {
        return Err(format!("Audio file not found: {path}"));
    }
    if let Ok(decoded) = read_wav_file(path) {
        return Ok(decoded.to_stereo_at(rate));
    }
    Ok(ffmpeg_decode(path, rate)?.samples)
}

// ─────────────────────────────────────────────────────────────────────────────
// probe_audio
// ─────────────────────────────────────────────────────────────────────────────

pub fn probe_audio(path: &str, buckets: usize) -> Result<AudioInfo, String> {
    if !Path::new(path).exists() {
        return Err(format!("Audio file not found: {path}"));
    }
    let (decoded, reported_channels) = if let Ok(wav) = read_wav_file(path) {
        (wav, None)
    } else {
        let (rate, ch) = ffmpeg_native_meta(path)?;
        (ffmpeg_decode(path, rate)?, Some(ch))
    };

    let channels = reported_channels.unwrap_or(decoded.channels);
    let duration_sec = decoded.duration_sec();
    let peaks = compute_peaks(&decoded, buckets);
    Ok(AudioInfo {
        sample_rate: decoded.sample_rate,
        channels,
        duration_sec,
        peaks,
    })
}

fn compute_peaks(decoded: &DecodedAudio, buckets: usize) -> Vec<(f32, f32)> {
    let ch = (decoded.channels as usize).max(1);
    let frames = decoded.frames();
    if frames == 0 || buckets == 0 {
        return Vec::new();
    }
    let buckets = buckets.min(frames).max(1);
    let mut peaks = Vec::with_capacity(buckets);
    for b in 0..buckets {
        let start = b * frames / buckets;
        let end = (((b + 1) * frames) / buckets).max(start + 1).min(frames);
        let mut mn = f32::INFINITY;
        let mut mx = f32::NEG_INFINITY;
        for i in start..end {
            let base = i * ch;
            let mut sum = 0.0f32;
            for k in 0..ch {
                sum += decoded.samples[base + k];
            }
            let mono = sum / ch as f32;
            if mono < mn {
                mn = mono;
            }
            if mono > mx {
                mx = mono;
            }
        }
        if !mn.is_finite() {
            mn = 0.0;
        }
        if !mx.is_finite() {
            mx = 0.0;
        }
        peaks.push((mn.clamp(-1.0, 1.0), mx.clamp(-1.0, 1.0)));
    }
    peaks
}

// ─────────────────────────────────────────────────────────────────────────────
// render_audio
// ─────────────────────────────────────────────────────────────────────────────

fn db_to_linear(db: f64) -> f64 {
    10f64.powf(db / 20.0)
}

fn validate_project(project: &AudioProject) -> Result<(), String> {
    if project.clips.is_empty() {
        return Err("Audio project has no clips".to_string());
    }
    if project.sample_rate < MIN_RATE || project.sample_rate > MAX_RATE {
        return Err(format!(
            "Sample rate {} Hz is outside {MIN_RATE}..={MAX_RATE} Hz",
            project.sample_rate
        ));
    }
    let mut total = 0.0f64;
    let mut max_overlay = 0.0f64;
    for (i, clip) in project.clips.iter().enumerate() {
        let n = i + 1;
        if clip.end_sec <= clip.start_sec {
            return Err(format!(
                "Clip {n}: endSec ({}) must be greater than startSec ({})",
                clip.end_sec, clip.start_sec
            ));
        }
        if clip.fade_in_sec < 0.0 || clip.fade_out_sec < 0.0 {
            return Err(format!("Clip {n}: fades must be non-negative"));
        }
        if clip.path.is_none() {
            match clip.tone_hz {
                Some(hz) if hz > 0.0 => {}
                Some(_) => return Err(format!("Clip {n}: tone frequency must be positive")),
                None => {
                    return Err(format!(
                        "Clip {n} has neither a source path nor a tone frequency"
                    ));
                }
            }
        }
        let dur = clip.end_sec - clip.start_sec;
        total += dur;
        if let Some(t) = clip.overlay_at_sec {
            max_overlay = max_overlay.max(t.max(0.0));
        }
    }
    if total + max_overlay > MAX_TOTAL_SEC {
        return Err(format!(
            "Audio project duration ({} s) exceeds the 2 hour limit",
            total + max_overlay
        ));
    }
    Ok(())
}

fn generate_tone(hz: f64, dur_sec: f64, rate: u32) -> Vec<f32> {
    let frames = ((dur_sec.max(0.0)) * rate as f64).round() as usize;
    let mut out = Vec::with_capacity(frames * 2);
    let omega = std::f64::consts::TAU * hz / rate as f64;
    let amp = 0.8f64;
    for i in 0..frames {
        let s = (omega * i as f64).sin() * amp;
        out.push(s as f32);
        out.push(s as f32);
    }
    out
}

/// Apply a gain (dB) and linear fade-in/fade-out to stereo interleaved samples.
fn apply_gain_fades(
    samples: &mut [f32],
    gain_db: f64,
    fade_in_sec: f64,
    fade_out_sec: f64,
    rate: u32,
) {
    let frames = samples.len() / 2;
    if frames == 0 {
        return;
    }
    let gain = db_to_linear(gain_db) as f32;
    let fade_in = (fade_in_sec * rate as f64).round() as usize;
    let fade_out = (fade_out_sec * rate as f64).round() as usize;
    for i in 0..frames {
        let mut env = gain;
        if fade_in > 0 && i < fade_in {
            env *= i as f32 / fade_in as f32;
        }
        if fade_out > 0 {
            let remaining = frames - i;
            if remaining < fade_out {
                env *= remaining as f32 / fade_out as f32;
            }
        }
        samples[i * 2] *= env;
        samples[i * 2 + 1] *= env;
    }
}

pub fn render_audio(
    project: &AudioProject,
    output_path: &str,
) -> Result<AudioRendered, String> {
    validate_project(project)?;
    let rate = project.sample_rate;

    let mut out: Vec<f32> = Vec::new();

    for (i, clip) in project.clips.iter().enumerate() {
        let declared_dur = clip.end_sec - clip.start_sec;
        let mut clip_samples = if let Some(path) = &clip.path {
            let source = load_source_stereo(path, rate)?;
            let total_frames = source.len() / 2;
            let start_f = ((clip.start_sec * rate as f64).round() as usize).min(total_frames);
            let end_f = ((clip.end_sec * rate as f64).round() as usize).min(total_frames);
            if end_f <= start_f {
                Vec::new()
            } else {
                source[start_f * 2..end_f * 2].to_vec()
            }
        } else {
            let hz = clip
                .tone_hz
                .ok_or_else(|| format!("Clip {}: missing tone frequency", i + 1))?;
            generate_tone(hz, declared_dur, rate)
        };

        apply_gain_fades(
            &mut clip_samples,
            clip.gain_db,
            clip.fade_in_sec,
            clip.fade_out_sec,
            rate,
        );

        let pos_frames = match clip.overlay_at_sec {
            Some(t) => (t.max(0.0) * rate as f64).round() as usize,
            None => out.len() / 2,
        };
        let clip_frames = clip_samples.len() / 2;
        let need = pos_frames.saturating_add(clip_frames);
        if need * 2 > out.len() {
            out.resize(need * 2, 0.0);
        }
        let base = pos_frames * 2;
        for (k, s) in clip_samples.iter().enumerate() {
            out[base + k] += *s;
        }
    }

    if project.master_gain_db != 0.0 {
        let g = db_to_linear(project.master_gain_db) as f32;
        for s in out.iter_mut() {
            *s *= g;
        }
    }

    if project.normalize {
        let peak = out.iter().fold(0.0f32, |m, s| m.max(s.abs()));
        if peak > 0.0 {
            let target = db_to_linear(-1.0) as f32;
            let scale = target / peak;
            for s in out.iter_mut() {
                *s *= scale;
            }
        }
    }

    // Hard clip to the valid [-1, 1] range.
    for s in out.iter_mut() {
        *s = s.clamp(-1.0, 1.0);
    }

    let peak = out.iter().fold(0.0f32, |m, s| m.max(s.abs()));
    let peak_dbfs = if peak > 0.0 {
        20.0 * (peak as f64).log10()
    } else {
        -120.0
    };
    let duration_sec = out.len() as f64 / 2.0 / rate as f64;

    write_output(&out, rate, output_path)?;

    let bytes = fs::metadata(output_path).map(|m| m.len()).unwrap_or(0);
    Ok(AudioRendered {
        path: output_path.to_string(),
        duration_sec,
        bytes,
        peak_dbfs,
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// Output writers
// ─────────────────────────────────────────────────────────────────────────────

fn temp_output_path(output: &str) -> PathBuf {
    let p = Path::new(output);
    let dir = match p.parent() {
        Some(d) if !d.as_os_str().is_empty() => d.to_path_buf(),
        _ => PathBuf::from("."),
    };
    let stem = p
        .file_stem()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "audio".to_string());
    let ext = p
        .extension()
        .map(|e| e.to_string_lossy().to_string())
        .unwrap_or_default();
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.subsec_nanos())
        .unwrap_or(0);
    let uniq = format!("{}-{}", std::process::id(), nanos);
    let name = if ext.is_empty() {
        format!("{stem}.{uniq}.tmp")
    } else {
        format!("{stem}.{uniq}.{ext}")
    };
    dir.join(name)
}

fn build_pcm16_wav_bytes(samples: &[f32], rate: u32) -> Vec<u8> {
    let frames = samples.len() / 2;
    let data_bytes = (frames * 2 * 2) as u32; // frames × channels(2) × 2 bytes
    let riff_chunk_size = 36u32.saturating_add(data_bytes);
    let byte_rate = rate * 2 * 2;
    let block_align: u16 = 2 * 2;

    let mut out = Vec::with_capacity(44 + data_bytes as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_chunk_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&2u16.to_le_bytes());
    out.extend_from_slice(&rate.to_le_bytes());
    out.extend_from_slice(&byte_rate.to_le_bytes());
    out.extend_from_slice(&block_align.to_le_bytes());
    out.extend_from_slice(&16u16.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());

    for &s in samples {
        let v = (s.clamp(-1.0, 1.0) * 32767.0).round() as i32;
        let v = v.clamp(-32768, 32767) as i16;
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

fn write_output(samples: &[f32], rate: u32, output_path: &str) -> Result<(), String> {
    let ext = Path::new(output_path)
        .extension()
        .map(|e| e.to_string_lossy().to_ascii_lowercase())
        .unwrap_or_default();
    let tmp = temp_output_path(output_path);

    if ext.is_empty() || ext == "wav" {
        let bytes = build_pcm16_wav_bytes(samples, rate);
        fs::write(&tmp, bytes).map_err(|e| format!("Write WAV {}: {e}", tmp.display()))?;
        fs::rename(&tmp, output_path).map_err(|e| {
            let _ = fs::remove_file(&tmp);
            format!("Finalize {output_path}: {e}")
        })?;
        Ok(())
    } else {
        encode_with_ffmpeg(samples, rate, &tmp, output_path, &ext)
    }
}

fn encode_with_ffmpeg(
    samples: &[f32],
    rate: u32,
    tmp: &Path,
    output_path: &str,
    ext: &str,
) -> Result<(), String> {
    let bin = resolve_ffmpeg_bin();
    let mut child = match Command::new(&bin)
        .args(["-v", "error", "-y", "-f", "f32le", "-ar"])
        .arg(rate.to_string())
        .args(["-ac", "2", "-i", "-"])
        .arg(tmp)
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
    {
        Ok(c) => c,
        Err(_) => {
            return Err(format!(
                "Encoding to .{ext} needs ffmpeg; WAV files work without it"
            ));
        }
    };

    {
        let mut stdin = match child.stdin.take() {
            Some(s) => s,
            None => {
                let _ = child.kill();
                let _ = child.wait();
                let _ = fs::remove_file(tmp);
                return Err("ffmpeg input pipe was unavailable".to_string());
            }
        };
        let mut buf = Vec::with_capacity(samples.len() * 4);
        for s in samples {
            buf.extend_from_slice(&s.to_le_bytes());
        }
        if let Err(e) = stdin.write_all(&buf) {
            let _ = child.kill();
            let _ = child.wait();
            let _ = fs::remove_file(tmp);
            return Err(format!("Feed ffmpeg input: {e}"));
        }
    }

    let result = child.wait_with_output();
    match result {
        Ok(out) if out.status.success() => {}
        Ok(out) => {
            let err = String::from_utf8_lossy(&out.stderr);
            let _ = fs::remove_file(tmp);
            return Err(format!(
                "ffmpeg failed to encode .{ext}: {}",
                err.trim()
            ));
        }
        Err(e) => {
            let _ = fs::remove_file(tmp);
            return Err(format!("ffmpeg encode wait: {e}"));
        }
    }

    fs::rename(tmp, output_path).map_err(|e| {
        let _ = fs::remove_file(tmp);
        format!("Finalize {output_path}: {e}")
    })
}

// ─────────────────────────────────────────────────────────────────────────────
// Tests
// ─────────────────────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;

    fn tone_clip(hz: f64, start: f64, end: f64, overlay_at: Option<f64>) -> AudioClip {
        AudioClip {
            path: None,
            tone_hz: Some(hz),
            start_sec: start,
            end_sec: end,
            gain_db: 0.0,
            fade_in_sec: 0.0,
            fade_out_sec: 0.0,
            overlay_at_sec: overlay_at,
        }
    }

    fn project_with(clips: Vec<AudioClip>) -> AudioProject {
        AudioProject {
            clips,
            normalize: false,
            master_gain_db: 0.0,
            sample_rate: 48_000,
        }
    }

    fn temp_path(name: &str) -> PathBuf {
        std::env::temp_dir().join(format!(
            "parabola_audio_edit_{}_{}",
            std::process::id(),
            name
        ))
    }

    /// Write a mono 16-bit PCM WAV from an existing sample buffer.
    fn write_mono_wav(path: &Path, rate: u32, samples: &[i16]) {
        let data_bytes = (samples.len() * 2) as u32;
        let riff_chunk_size = 36 + data_bytes;
        let byte_rate = rate * 2;
        let block_align = 2u16;
        let mut out = Vec::with_capacity(44 + data_bytes as usize);
        out.extend_from_slice(b"RIFF");
        out.extend_from_slice(&riff_chunk_size.to_le_bytes());
        out.extend_from_slice(b"WAVE");
        out.extend_from_slice(b"fmt ");
        out.extend_from_slice(&16u32.to_le_bytes());
        out.extend_from_slice(&1u16.to_le_bytes());
        out.extend_from_slice(&1u16.to_le_bytes());
        out.extend_from_slice(&rate.to_le_bytes());
        out.extend_from_slice(&byte_rate.to_le_bytes());
        out.extend_from_slice(&block_align.to_le_bytes());
        out.extend_from_slice(&16u16.to_le_bytes());
        out.extend_from_slice(b"data");
        out.extend_from_slice(&data_bytes.to_le_bytes());
        for &s in samples {
            out.extend_from_slice(&s.to_le_bytes());
        }
        fs::write(path, out).expect("write test wav");
    }

    #[test]
    fn renders_tones_and_probes_waveform() {
        let out = temp_path("tones.wav");
        let _ = fs::remove_file(&out);

        let project = project_with(vec![
            tone_clip(440.0, 0.0, 1.0, None),
            tone_clip(220.0, 0.0, 0.5, None),
        ]);
        let rendered = render_audio(&project, out.to_str().unwrap()).expect("render tones");
        assert!(
            (rendered.duration_sec - 1.5).abs() < 0.001,
            "rendered duration was {}",
            rendered.duration_sec
        );

        let info = probe_audio(out.to_str().unwrap(), 200).expect("probe tones");
        assert_eq!(info.channels, 2);
        assert_eq!(info.sample_rate, 48_000);
        assert!(
            (info.duration_sec - 1.5).abs() < 0.001,
            "probed duration was {}",
            info.duration_sec
        );
        assert!(!info.peaks.is_empty(), "peaks should not be empty");
        assert_eq!(info.peaks.len(), 200);

        let _ = fs::remove_file(&out);
    }

    #[test]
    fn trims_source_with_fade_in() {
        let src = temp_path("src_mono_22050.wav");
        let out = temp_path("trimmed.wav");
        let _ = fs::remove_file(&src);
        let _ = fs::remove_file(&out);

        // 1 second of a 220 Hz sine, mono, 22050 Hz, 16-bit PCM.
        let rate = 22_050u32;
        let mut samples = Vec::with_capacity(rate as usize);
        for i in 0..(rate as usize) {
            let s = (std::f64::consts::TAU * 220.0 * i as f64 / rate as f64).sin() * 0.6;
            samples.push((s * 32767.0).round() as i16);
        }
        write_mono_wav(&src, rate, &samples);

        let clip = AudioClip {
            path: Some(src.to_string_lossy().to_string()),
            tone_hz: None,
            start_sec: 0.25,
            end_sec: 0.75,
            gain_db: 0.0,
            fade_in_sec: 0.05,
            fade_out_sec: 0.05,
            overlay_at_sec: None,
        };
        let project = project_with(vec![clip]);
        let rendered = render_audio(&project, out.to_str().unwrap()).expect("render trimmed");
        assert!(
            (rendered.duration_sec - 0.5).abs() < 0.001,
            "rendered duration was {}",
            rendered.duration_sec
        );

        let decoded = read_wav_file(out.to_str().unwrap()).expect("read rendered wav");
        assert_eq!(decoded.channels, 2);
        assert_eq!(decoded.sample_rate, 48_000);
        // Fade-in starts at the clip start, so the very first sample is ~0.
        assert!(
            decoded.samples[0].abs() < 0.02,
            "first sample should be near zero after fade-in, got {}",
            decoded.samples[0]
        );

        let _ = fs::remove_file(&src);
        let _ = fs::remove_file(&out);
    }

    #[test]
    fn normalize_reaches_minus_one_dbfs() {
        let out = temp_path("normalized.wav");
        let _ = fs::remove_file(&out);

        let mut project = project_with(vec![tone_clip(440.0, 0.0, 1.0, None)]);
        project.normalize = true;
        let rendered = render_audio(&project, out.to_str().unwrap()).expect("render normalized");
        assert!(
            (rendered.peak_dbfs - (-1.0)).abs() < 0.1,
            "peak should be -1 dBFS, got {}",
            rendered.peak_dbfs
        );

        let _ = fs::remove_file(&out);
    }

    #[test]
    fn overlay_mixes_without_lengthening_when_it_fits() {
        let plain = temp_path("overlay_plain.wav");
        let mixed = temp_path("overlay_mixed.wav");
        let _ = fs::remove_file(&plain);
        let _ = fs::remove_file(&mixed);

        let base = tone_clip(440.0, 0.0, 1.0, None);
        let overlay = tone_clip(220.0, 0.0, 0.5, Some(0.25));

        let r_plain = render_audio(&project_with(vec![base.clone()]), plain.to_str().unwrap())
            .expect("render plain");
        let r_mixed = render_audio(&project_with(vec![base, overlay]), mixed.to_str().unwrap())
            .expect("render mixed");

        // The overlay ends at 0.75 s, inside the 1 s base, so length is unchanged.
        assert!(
            (r_mixed.duration_sec - r_plain.duration_sec).abs() < 0.001,
            "overlay should not lengthen the timeline: {} vs {}",
            r_mixed.duration_sec,
            r_plain.duration_sec
        );
        assert!((r_mixed.duration_sec - 1.0).abs() < 0.001);

        // The files should have the same byte size (same duration, same format).
        assert_eq!(r_mixed.bytes, r_plain.bytes);

        let _ = fs::remove_file(&plain);
        let _ = fs::remove_file(&mixed);
    }

    #[test]
    fn invalid_projects_error_and_leave_no_file() {
        let out = temp_path("invalid.wav");
        let _ = fs::remove_file(&out);

        let empty = project_with(vec![]);
        assert!(render_audio(&empty, out.to_str().unwrap()).is_err());
        assert!(!Path::new(out.to_str().unwrap()).exists());

        let bad_range = project_with(vec![tone_clip(440.0, 0.5, 0.5, None)]);
        assert!(render_audio(&bad_range, out.to_str().unwrap()).is_err());
        assert!(!Path::new(out.to_str().unwrap()).exists());
    }

    #[test]
    fn ffmpeg_round_trip_to_mp3() {
        let bin = resolve_ffmpeg_bin();
        let available = Command::new(&bin)
            .arg("-version")
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false);
        if !available {
            println!("skipping ffmpeg round-trip: `{bin} -version` failed");
            return;
        }

        let out = temp_path("roundtrip.mp3");
        let _ = fs::remove_file(&out);

        let project = project_with(vec![tone_clip(440.0, 0.0, 0.75, None)]);
        let rendered = render_audio(&project, out.to_str().unwrap())
            .expect("ffmpeg should encode the mp3");
        assert!(rendered.bytes > 0);
        assert!(Path::new(out.to_str().unwrap()).exists());

        let info = probe_audio(out.to_str().unwrap(), 100).expect("probe mp3");
        assert!(
            (info.duration_sec - 0.75).abs() < 0.1,
            "mp3 duration was {}",
            info.duration_sec
        );
        assert!(!info.peaks.is_empty());

        let _ = fs::remove_file(&out);
    }
}
