//! Portable, compressed QR-code sharing & verification for PARABOLA Charts & Cases.
//!
//! Wire format (`parabola://` v1):
//! - Compact JSON payload -> BLAKE3 8-hex-char digest (`hash8`) -> DEFLATE best -> URL-safe base64 (no pad)
//! - Single frame (`encoded.len() <= 1200`):
//!     `parabola://v1/s/<hash8>/<encoded>`
//! - Multipart animated frames (`chunk_len = 900`, `idx` in `1..=total`):
//!     `parabola://v1/p/<idx>/<total>/<hash8>/<chunk>`

use std::collections::{BTreeMap, HashSet};
use std::io::{Read, Write};

use crate::codec::{decode_base64_url_nopad, encode_base64_url_nopad};
use chrono::Utc;
use flate2::Compression;
use flate2::read::DeflateDecoder;
use flate2::write::DeflateEncoder;
use image::imageops::FilterType;
use image::{DynamicImage, GrayImage, Rgba, RgbaImage};
use qrcode::{EcLevel, QrCode, types::Color};
use rqrr::PreparedImage;
use serde::{Deserialize, Serialize};

use crate::cases::{
    CaseChartInput, InvestigationCase, create_case, get_case, record_to_chart_input,
    save_case_zr_page, update_case_meta, upsert_case_chart, upsert_case_note,
};

const SINGLE_FRAME_MAX_B64_LEN: usize = 1200;
const MULTIPART_CHUNK_LEN: usize = 900;
const MAX_DECOMPRESSED_BYTES: usize = 2 * 1024 * 1024;
const MAX_MULTIPART_FRAMES: usize = 128;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharedNote {
    pub title: String,
    pub content: String,
    #[serde(default)]
    pub linked_chart_index: Option<usize>,
    #[serde(default)]
    pub pinned: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SharedZrPage {
    pub title: String,
    #[serde(default)]
    pub chart_index: Option<usize>,
    pub lot_index: u8,
    pub lot_name: String,
    pub span_years: f64,
    #[serde(default)]
    pub expanded_keys: Vec<String>,
    #[serde(default)]
    pub notes: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum SharedPayload {
    Chart {
        chart: CaseChartInput,
        exported_utc: String,
    },
    #[serde(rename_all = "camelCase")]
    Case {
        title: String,
        category: String,
        #[serde(default)]
        summary: String,
        #[serde(default)]
        tags: Vec<String>,
        #[serde(default)]
        subject_pronouns: Option<String>,
        #[serde(default)]
        primary_chart_index: Option<usize>,
        charts: Vec<CaseChartInput>,
        #[serde(default)]
        notes: Vec<SharedNote>,
        #[serde(default)]
        zr_pages: Vec<SharedZrPage>,
        #[serde(default)]
        omitted_media_count: usize,
        exported_utc: String,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QrFrameOut {
    pub index: usize,
    pub total: usize,
    pub uri: String,
    pub size: usize,
    pub rows: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareQrBundle {
    pub kind: String,
    pub title: String,
    pub subtitle: String,
    pub hash8: String,
    pub compressed_bytes: usize,
    pub is_multipart: bool,
    pub omitted_media_count: usize,
    pub primary_uri: String,
    pub all_uris_text: String,
    pub frames: Vec<QrFrameOut>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub enum ShareInspection {
    #[serde(rename_all = "camelCase")]
    Incomplete {
        hash8: String,
        received_parts: Vec<usize>,
        total_parts: usize,
    },
    #[serde(rename_all = "camelCase")]
    Ready {
        kind: String,
        hash8: String,
        title: String,
        subtitle: String,
        category: String,
        chart_count: usize,
        note_count: usize,
        zr_count: usize,
        omitted_media_count: usize,
        charts_preview: Vec<String>,
        payload: SharedPayload,
    },
}

fn payload_summary_fields(
    payload: &SharedPayload,
) -> (
    String,
    String,
    String,
    String,
    usize,
    usize,
    usize,
    usize,
    Vec<String>,
) {
    match payload {
        SharedPayload::Chart { chart, .. } => {
            let date = match (chart.month, chart.day) {
                (Some(m), Some(d)) => format!("{:04}-{:02}-{:02}", chart.year, m, d),
                (Some(m), None) => format!("{:04}-{:02}", chart.year, m),
                _ => format!("{:04}", chart.year),
            };
            let loc = chart
                .location_name
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or("No location");
            let time = chart
                .time_str
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(&chart.time_type);
            let sub = format!("{} • {} • {}", date, time, loc);
            (
                "chart".to_string(),
                chart.label.clone(),
                sub.clone(),
                chart.role.clone(),
                1,
                0,
                0,
                0,
                vec![format!("{} ({})", chart.label, sub)],
            )
        }
        SharedPayload::Case {
            title,
            category,
            charts,
            notes,
            zr_pages,
            omitted_media_count,
            ..
        } => {
            let mut parts = vec![format!(
                "{} chart{}",
                charts.len(),
                if charts.len() == 1 { "" } else { "s" }
            )];
            if !notes.is_empty() {
                parts.push(format!(
                    "{} note{}",
                    notes.len(),
                    if notes.len() == 1 { "" } else { "s" }
                ));
            }
            if !zr_pages.is_empty() {
                parts.push(format!("{} ZR", zr_pages.len()));
            }
            let preview = charts
                .iter()
                .map(|c| {
                    let date = match (c.month, c.day) {
                        (Some(m), Some(d)) => format!("{:04}-{:02}-{:02}", c.year, m, d),
                        (Some(m), None) => format!("{:04}-{:02}", c.year, m),
                        _ => format!("{:04}", c.year),
                    };
                    format!("{} [{}] • {}", c.label, c.role, date)
                })
                .collect();
            (
                "case".to_string(),
                title.clone(),
                parts.join(" • "),
                category.clone(),
                charts.len(),
                notes.len(),
                zr_pages.len(),
                *omitted_media_count,
                preview,
            )
        }
    }
}

fn build_qr_frame(index: usize, total: usize, uri: String) -> Result<QrFrameOut, String> {
    let code = QrCode::with_error_correction_level(uri.as_bytes(), EcLevel::M)
        .or_else(|_| QrCode::with_error_correction_level(uri.as_bytes(), EcLevel::L))
        .map_err(|e| format!("Failed to build QR frame {index}/{total}: {e}"))?;

    let size = code.width();
    let colors = code.to_colors();
    let mut rows = Vec::with_capacity(size);
    for y in 0..size {
        let mut row = String::with_capacity(size);
        for x in 0..size {
            let bit = match colors[y * size + x] {
                Color::Dark => '1',
                Color::Light => '0',
            };
            row.push(bit);
        }
        rows.push(row);
    }

    Ok(QrFrameOut {
        index,
        total,
        uri,
        size,
        rows,
    })
}

/// Encodes an arbitrary short UTF-8 URL or text snippet (such as a LAN Smart-TV
/// WebSocket/HTTP stage URL) into a single QR matrix frame (`QrFrameOut`).
pub fn encode_text_qr_matrix(text: &str) -> Result<QrFrameOut, String> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Err("EncodeTextQr text cannot be empty".to_string());
    }
    if trimmed.len() > 2048 {
        return Err("EncodeTextQr text exceeds 2048 bytes".to_string());
    }
    build_qr_frame(1, 1, trimmed.to_string())
}

fn compress_and_hash_payload(payload: &SharedPayload) -> Result<(String, usize, String), String> {
    let json_bytes =
        serde_json::to_vec(payload).map_err(|e| format!("Serialize share payload: {e}"))?;
    let digest_hex = blake3::hash(&json_bytes).to_hex().to_string();
    let hash8 = digest_hex[..8].to_string();

    let mut encoder = DeflateEncoder::new(Vec::new(), Compression::best());
    encoder
        .write_all(&json_bytes)
        .map_err(|e| format!("Compress share payload: {e}"))?;
    let compressed = encoder
        .finish()
        .map_err(|e| format!("Finalize compressed payload: {e}"))?;
    let compressed_bytes = compressed.len();
    let encoded = encode_base64_url_nopad(&compressed);
    Ok((hash8, compressed_bytes, encoded))
}

/// Self-contained portable `.parabola` bundle for Quick Share, AirDrop, Files, or desktop sharing.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareBundleFileEnvelope {
    pub format: String,
    pub kind: String,
    pub title: String,
    pub subtitle: String,
    pub hash8: String,
    pub exported_utc: String,
    pub payload_b64: String,
    /// Chart photos, by the chart's position in the payload. Bundles only: a QR
    /// frame cannot hold an image.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub photos: Vec<BundleChartPhoto>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BundleChartPhoto {
    pub chart_index: usize,
    #[serde(flatten)]
    pub photo: crate::cases::SharedChartPhoto,
}

/// Room for a few 25 MiB photos as base64 next to the chart data.
const MAX_BUNDLE_BYTES: u64 = 96 * 1024 * 1024;
const MAX_BUNDLE_PHOTOS: usize = 64;
const MAX_BUNDLE_PHOTO_B64: usize = 16 * 1024 * 1024;

pub fn encode_payload_to_qr_bundle(payload: &SharedPayload) -> Result<ShareQrBundle, String> {
    let (hash8, compressed_bytes, encoded) = compress_and_hash_payload(payload)?;

    let uris: Vec<String> = if encoded.len() <= SINGLE_FRAME_MAX_B64_LEN {
        vec![format!("parabola://v1/s/{hash8}/{encoded}")]
    } else {
        let chunks: Vec<&str> = encoded
            .as_bytes()
            .chunks(MULTIPART_CHUNK_LEN)
            .map(|c| std::str::from_utf8(c).map_err(|e| format!("Share encoding is not ASCII: {e}")))
            .collect::<Result<_, _>>()?;
        let total = chunks.len();
        if total > MAX_MULTIPART_FRAMES {
            return Err(format!(
                "Case is too large to fit inside {MAX_MULTIPART_FRAMES} QR frames ({total} required)."
            ));
        }
        chunks
            .into_iter()
            .enumerate()
            .map(|(i, chunk)| format!("parabola://v1/p/{}/{total}/{hash8}/{chunk}", i + 1))
            .collect()
    };

    let total = uris.len();
    let mut frames = Vec::with_capacity(total);
    for (i, uri) in uris.iter().enumerate() {
        frames.push(build_qr_frame(i + 1, total, uri.clone())?);
    }

    let (kind, title, subtitle, _, _, _, _, omitted_media_count, _) =
        payload_summary_fields(payload);
    let primary_uri = uris.first().cloned().unwrap_or_default();
    let all_uris_text = uris.join("\n");

    Ok(ShareQrBundle {
        kind,
        title,
        subtitle,
        hash8,
        compressed_bytes,
        is_multipart: total > 1,
        omitted_media_count,
        primary_uri,
        all_uris_text,
        frames,
    })
}

fn build_chart_shared_payload(
    case_id: Option<&str>,
    chart_id: Option<&str>,
    chart: Option<CaseChartInput>,
) -> Result<SharedPayload, String> {
    let mut input = if let Some(c) = chart {
        c
    } else if let Some(cid) = case_id.map(str::trim).filter(|s| !s.is_empty()) {
        let case = get_case(cid).ok_or_else(|| format!("Case '{cid}' not found"))?;
        let target_rec = if let Some(chid) = chart_id.map(str::trim).filter(|s| !s.is_empty()) {
            case.charts
                .iter()
                .find(|c| c.id == chid)
                .ok_or_else(|| format!("Chart '{chid}' not found in case '{cid}'"))?
        } else if let Some(ref pid) = case.primary_chart_id {
            case.charts
                .iter()
                .find(|c| &c.id == pid)
                .or_else(|| case.charts.first())
                .ok_or_else(|| format!("Case '{cid}' has no charts to share"))?
        } else {
            case.charts
                .first()
                .ok_or_else(|| format!("Case '{cid}' has no charts to share"))?
        };
        record_to_chart_input(target_rec)
    } else {
        return Err("EncodeChartShareQr requires either 'chart' or 'case_id'".to_string());
    };
    input.id = None;
    crate::cases::attach_outgoing_chart_settings(&mut input, "Received via PARABOLA Share");

    Ok(SharedPayload::Chart {
        chart: input,
        exported_utc: Utc::now().to_rfc3339(),
    })
}

pub fn encode_chart_share_qr(
    case_id: Option<&str>,
    chart_id: Option<&str>,
    chart: Option<CaseChartInput>,
) -> Result<ShareQrBundle, String> {
    let payload = build_chart_shared_payload(case_id, chart_id, chart)?;
    encode_payload_to_qr_bundle(&payload)
}

fn build_case_shared_payload(
    case_id: &str,
    include_notes: bool,
    include_zr: bool,
) -> Result<SharedPayload, String> {
    let cid = case_id.trim();
    if cid.is_empty() {
        return Err("case_id cannot be empty".to_string());
    }
    let case = get_case(cid).ok_or_else(|| format!("Case '{cid}' not found"))?;

    let mut chart_id_to_index = BTreeMap::new();
    let mut charts = Vec::with_capacity(case.charts.len());
    for (idx, rec) in case.charts.iter().enumerate() {
        chart_id_to_index.insert(rec.id.clone(), idx);
        let mut inp = record_to_chart_input(rec);
        inp.id = None;
        crate::cases::attach_outgoing_chart_settings(&mut inp, "Received via PARABOLA Share");
        charts.push(inp);
    }

    let primary_chart_index = case
        .primary_chart_id
        .as_ref()
        .and_then(|pid| chart_id_to_index.get(pid).copied());

    let notes = if include_notes {
        case.notes
            .iter()
            .map(|n| SharedNote {
                title: n.title.clone(),
                content: n.content.clone(),
                linked_chart_index: n
                    .linked_chart_id
                    .as_ref()
                    .and_then(|id| chart_id_to_index.get(id).copied()),
                pinned: n.pinned,
            })
            .collect()
    } else {
        Vec::new()
    };

    let zr_pages = if include_zr {
        case.zr_pages
            .iter()
            .map(|z| SharedZrPage {
                title: z.title.clone(),
                chart_index: chart_id_to_index.get(&z.chart_id).copied(),
                lot_index: z.lot_index,
                lot_name: z.lot_name.clone(),
                span_years: z.span_years,
                expanded_keys: z.expanded_keys.clone(),
                notes: z.notes.clone(),
            })
            .collect()
    } else {
        Vec::new()
    };

    Ok(SharedPayload::Case {
        title: case.title,
        category: case.category,
        summary: case.summary,
        tags: case.tags,
        subject_pronouns: case.subject_pronouns,
        primary_chart_index,
        charts,
        notes,
        zr_pages,
        omitted_media_count: case.media.len(),
        exported_utc: Utc::now().to_rfc3339(),
    })
}

pub fn encode_case_share_qr(
    case_id: &str,
    include_notes: bool,
    include_zr: bool,
) -> Result<ShareQrBundle, String> {
    let payload = build_case_shared_payload(case_id, include_notes, include_zr)?;
    encode_payload_to_qr_bundle(&payload)
}

/// Exports a portable `.parabola` bundle file (no frame limit) for AirDrop / Quick Share / Files.
pub fn export_share_bundle_file(
    case_id: Option<&str>,
    chart_id: Option<&str>,
    chart: Option<CaseChartInput>,
    include_notes: bool,
    include_zr: bool,
    output_path: &str,
) -> Result<(String, String, String), String> {
    export_share_bundle_file_with_photos(case_id, chart_id, chart, include_notes, include_zr, false, output_path)
}

/// Source chart ids in payload order (what `chart_index` refers to).
fn bundle_source_chart_ids(
    case_id: Option<&str>,
    chart_id: Option<&str>,
    inline_chart: bool,
) -> Vec<(String, String)> {
    let Some(cid) = case_id.map(str::trim).filter(|s| !s.is_empty()) else {
        return Vec::new();
    };
    let Some(case) = get_case(cid) else {
        return Vec::new();
    };
    // A chart_id names the shared chart (even when its data is also sent inline);
    // an inline chart without one has no stored photo; otherwise it's the whole case.
    match chart_id.map(str::trim).filter(|s| !s.is_empty()) {
        Some(chid) if case.charts.iter().any(|c| c.id == chid) => vec![(cid.to_string(), chid.to_string())],
        Some(_) => Vec::new(),
        None if inline_chart => Vec::new(),
        None => case.charts.iter().map(|c| (cid.to_string(), c.id.clone())).collect(),
    }
}

pub fn export_share_bundle_file_with_photos(
    case_id: Option<&str>,
    chart_id: Option<&str>,
    chart: Option<CaseChartInput>,
    include_notes: bool,
    include_zr: bool,
    include_photos: bool,
    output_path: &str,
) -> Result<(String, String, String), String> {
    let inline_chart = chart.is_some();
    let trimmed_out = output_path.trim();
    if trimmed_out.is_empty() {
        return Err("output_path cannot be empty".to_string());
    }
    let payload = if chart.is_some() || chart_id.is_some() {
        build_chart_shared_payload(case_id, chart_id, chart)?
    } else if let Some(cid) = case_id.map(str::trim).filter(|s| !s.is_empty()) {
        build_case_shared_payload(cid, include_notes, include_zr)?
    } else {
        return Err("ExportShareBundleFile requires case_id, chart_id, or chart".to_string());
    };

    let (hash8, _, payload_b64) = compress_and_hash_payload(&payload)?;
    let (kind, title, subtitle, _, _, _, _, _, _) = payload_summary_fields(&payload);
    let envelope = ShareBundleFileEnvelope {
        format: "parabola-bundle-v1".to_string(),
        kind,
        title: title.clone(),
        subtitle,
        hash8: hash8.clone(),
        exported_utc: Utc::now().to_rfc3339(),
        payload_b64,
        photos: Vec::new(),
    };
    let mut envelope = envelope;
    if include_photos {
        let cases_root = crate::cases::resolve_vault_cases_dir();
        for (idx, (cid, chid)) in bundle_source_chart_ids(case_id, chart_id, inline_chart).iter().enumerate() {
            if let Some(photo) = crate::cases::export_chart_photo_in_dir(&cases_root, cid, chid)? {
                envelope.photos.push(BundleChartPhoto { chart_index: idx, photo });
            }
        }
    }
    let json = serde_json::to_string_pretty(&envelope)
        .map_err(|e| format!("Failed to serialize .parabola bundle: {e}"))?;
    if json.len() as u64 > MAX_BUNDLE_BYTES {
        return Err("This bundle is too large to share; try it without photos".to_string());
    }
    if let Some(parent) = std::path::Path::new(trimmed_out).parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create bundle directory: {e}"))?;
        }
    }
    std::fs::write(trimmed_out, json)
        .map_err(|e| format!("Failed to write .parabola bundle '{trimmed_out}': {e}"))?;
    Ok((trimmed_out.to_string(), title, hash8))
}

fn read_bundle_file_text(file_path: &str) -> Result<String, String> {
    let trimmed = file_path.trim();
    if trimmed.is_empty() {
        return Err("file_path cannot be empty".to_string());
    }
    // One handle for the size check and the read, and a hard cap on the read itself.
    let f = std::fs::File::open(trimmed)
        .map_err(|e| format!("Cannot read .parabola bundle '{trimmed}': {e}"))?;
    let too_big = || "Bundle file exceeds the 96 MB safety limit".to_string();
    if f.metadata().map_err(|e| format!("Cannot read .parabola bundle '{trimmed}': {e}"))?.len()
        > MAX_BUNDLE_BYTES
    {
        return Err(too_big());
    }
    let mut text = String::new();
    f.take(MAX_BUNDLE_BYTES + 1)
        .read_to_string(&mut text)
        .map_err(|e| format!("Failed to read .parabola bundle '{trimmed}': {e}"))?;
    if text.len() as u64 > MAX_BUNDLE_BYTES {
        return Err(too_big());
    }
    Ok(text)
}

pub fn inspect_share_bundle_file(file_path: &str) -> Result<ShareInspection, String> {
    let text = read_bundle_file_text(file_path)?;
    inspect_share_payload(&[text])
}

pub fn import_share_bundle_file(
    file_path: &str,
    target_case_id: Option<&str>,
) -> Result<InvestigationCase, String> {
    let text = read_bundle_file_text(file_path)?;
    // The whole bundle is already capped at 96 MB; also bound how many photos we act on.
    let mut photos = serde_json::from_str::<ShareBundleFileEnvelope>(&text)
        .map(|e| e.photos)
        .unwrap_or_default();
    photos.truncate(MAX_BUNDLE_PHOTOS);
    photos.retain(|p| p.photo.data_base64.len() <= MAX_BUNDLE_PHOTO_B64);
    let (mut case, created) = import_share_payload_tracked(&[text], target_case_id)?;
    let cases_root = crate::cases::resolve_vault_cases_dir();
    for p in &photos {
        let Some(chart_id) = created.get(p.chart_index) else { continue };
        // A bad photo never costs the user the charts themselves.
        if let Ok(updated) = crate::cases::apply_shared_chart_photo_in_dir(&cases_root, &case.id, chart_id, &p.photo) {
            case = updated;
        }
    }
    Ok(case)
}

#[derive(Debug)]
enum ParsedUri {
    Single {
        hash8: String,
        b64: String,
    },
    Part {
        index: usize,
        total: usize,
        hash8: String,
        chunk: String,
    },
}

fn is_valid_hash8(s: &str) -> bool {
    s.len() == 8 && s.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'))
}

fn parse_single_uri(uri: &str) -> Result<ParsedUri, String> {
    let body = uri
        .strip_prefix("parabola://v1/")
        .ok_or_else(|| "Share URI must start with 'parabola://v1/'".to_string())?;
    if let Some(rest) = body.strip_prefix("s/") {
        let mut parts = rest.splitn(2, '/');
        let hash8 = parts.next().unwrap_or("");
        let b64 = parts.next().unwrap_or("");
        if !is_valid_hash8(hash8) || b64.is_empty() {
            return Err("Malformed single-frame PARABOLA share URI".to_string());
        }
        return Ok(ParsedUri::Single {
            hash8: hash8.to_string(),
            b64: b64.to_string(),
        });
    }
    if let Some(rest) = body.strip_prefix("p/") {
        let segs: Vec<&str> = rest.splitn(4, '/').collect();
        if segs.len() != 4 {
            return Err("Malformed multipart PARABOLA share URI".to_string());
        }
        let index: usize = segs[0]
            .parse()
            .map_err(|_| "Invalid multipart frame index".to_string())?;
        let total: usize = segs[1]
            .parse()
            .map_err(|_| "Invalid multipart frame total".to_string())?;
        let hash8 = segs[2];
        let chunk = segs[3];
        if total == 0
            || total > MAX_MULTIPART_FRAMES
            || index == 0
            || index > total
            || !is_valid_hash8(hash8)
            || chunk.is_empty()
        {
            return Err("Invalid multipart PARABOLA frame parameters".to_string());
        }
        return Ok(ParsedUri::Part {
            index,
            total,
            hash8: hash8.to_string(),
            chunk: chunk.to_string(),
        });
    }
    Err("Unsupported PARABOLA share URI version or frame kind".to_string())
}

/// Extracts `parabola://v1/...` tokens from free-form pasted text, lines, or scanner arrays.
pub fn extract_parabola_uris(inputs: &[String]) -> Vec<String> {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for raw in inputs {
        for token in raw.split_whitespace() {
            let trimmed = token.trim_matches(|c: char| {
                matches!(
                    c,
                    '"' | '\'' | '<' | '>' | '(' | ')' | '[' | ']' | ',' | ';'
                )
            });
            if let Some(pos) = trimmed.find("parabola://v1/") {
                let cand = &trimmed[pos..];
                if seen.insert(cand.to_string()) {
                    out.push(cand.to_string());
                }
            }
        }
    }
    out
}

fn decode_and_verify_payload(expected_hash8: &str, encoded: &str) -> Result<SharedPayload, String> {
    let compressed =
        decode_base64_url_nopad(encoded).map_err(|e| format!("Invalid base64url payload: {e}"))?;

    let decoder = DeflateDecoder::new(compressed.as_slice());
    let mut limited = decoder.take((MAX_DECOMPRESSED_BYTES + 1) as u64);
    let mut json_bytes = Vec::new();
    limited
        .read_to_end(&mut json_bytes)
        .map_err(|e| format!("Decompression failed (corrupted share payload): {e}"))?;
    if json_bytes.len() > MAX_DECOMPRESSED_BYTES {
        return Err("Decompressed share payload exceeds 2 MB safety limit".to_string());
    }

    let actual_hex = blake3::hash(&json_bytes).to_hex().to_string();
    let actual_hash8 = &actual_hex[..8];
    // Threat model: BLAKE3-8 is an integrity check against corruption only. Anyone can
    // recompute it, so it does not authenticate the sender.
    if actual_hash8 != expected_hash8 {
        return Err(format!(
            "BLAKE3 checksum mismatch (expected {expected_hash8}, got {actual_hash8}); payload may be truncated or tampered"
        ));
    }

    serde_json::from_slice::<SharedPayload>(&json_bytes)
        .map_err(|e| format!("Invalid PARABOLA share JSON structure: {e}"))
}

fn share_inspection_ready_from_payload(hash8: String, payload: SharedPayload) -> ShareInspection {
    let (
        kind,
        title,
        subtitle,
        category,
        chart_count,
        note_count,
        zr_count,
        omitted_media_count,
        charts_preview,
    ) = payload_summary_fields(&payload);
    ShareInspection::Ready {
        kind,
        hash8,
        title,
        subtitle,
        category,
        chart_count,
        note_count,
        zr_count,
        omitted_media_count,
        charts_preview,
        payload,
    }
}

pub fn inspect_share_payload(raw_inputs: &[String]) -> Result<ShareInspection, String> {
    for raw in raw_inputs {
        let trimmed = raw.trim();
        if trimmed.starts_with('{') && trimmed.contains("parabola-bundle-v1") {
            let env = serde_json::from_str::<ShareBundleFileEnvelope>(trimmed)
                .map_err(|e| format!("Invalid .parabola bundle JSON: {e}"))?;
            if env.format != "parabola-bundle-v1" {
                return Err(format!("Unsupported bundle format '{}'", env.format));
            }
            if !is_valid_hash8(&env.hash8) {
                return Err("Invalid BLAKE3 hash8 in .parabola bundle".to_string());
            }
            let payload = decode_and_verify_payload(&env.hash8, &env.payload_b64)?;
            return Ok(share_inspection_ready_from_payload(env.hash8, payload));
        }
    }

    let uris = extract_parabola_uris(raw_inputs);
    if uris.is_empty() {
        return Err(
            "No valid 'parabola://v1/' share code or '.parabola' bundle found in input."
                .to_string(),
        );
    }

    let mut parsed_list = Vec::with_capacity(uris.len());
    for u in &uris {
        parsed_list.push(parse_single_uri(u)?);
    }

    for p in &parsed_list {
        if let ParsedUri::Single { hash8, b64 } = p {
            let payload = decode_and_verify_payload(hash8, b64)?;
            return Ok(share_inspection_ready_from_payload(hash8.clone(), payload));
        }
    }

    // Group multipart chunks by hash8; reject mixed multipart hashes so we don't concatenate unrelated sets
    let mut hashes = HashSet::new();
    let mut totals = HashSet::new();
    let mut parts: BTreeMap<usize, String> = BTreeMap::new();
    let mut active_hash = String::new();
    let mut expected_total = 0usize;

    for p in parsed_list {
        if let ParsedUri::Part {
            index,
            total,
            hash8,
            chunk,
        } = p
        {
            hashes.insert(hash8.clone());
            totals.insert(total);
            active_hash = hash8;
            expected_total = total;
            parts.insert(index, chunk);
        }
    }

    if hashes.len() > 1 || totals.len() > 1 {
        return Err(
            "Input mixes multipart QR frames from different shares; scan or paste frames from one share at a time."
                .to_string(),
        );
    }

    let received_parts: Vec<usize> = parts.keys().copied().collect();
    if received_parts.len() < expected_total {
        return Ok(ShareInspection::Incomplete {
            hash8: active_hash,
            received_parts,
            total_parts: expected_total,
        });
    }

    let mut combined = String::with_capacity(expected_total * MULTIPART_CHUNK_LEN);
    for idx in 1..=expected_total {
        let Some(chunk) = parts.get(&idx) else {
            return Ok(ShareInspection::Incomplete {
                hash8: active_hash,
                received_parts,
                total_parts: expected_total,
            });
        };
        combined.push_str(chunk);
    }

    let payload = decode_and_verify_payload(&active_hash, &combined)?;
    Ok(share_inspection_ready_from_payload(active_hash, payload))
}

pub fn import_share_payload(
    raw_inputs: &[String],
    target_case_id: Option<&str>,
) -> Result<InvestigationCase, String> {
    import_share_payload_tracked(raw_inputs, target_case_id).map(|(case, _)| case)
}

/// Like [import_share_payload], plus the ids of the charts it created, in payload order.
fn import_share_payload_tracked(
    raw_inputs: &[String],
    target_case_id: Option<&str>,
) -> Result<(InvestigationCase, Vec<String>), String> {
    let inspection = inspect_share_payload(raw_inputs)?;
    let payload = match inspection {
        ShareInspection::Incomplete {
            received_parts,
            total_parts,
            ..
        } => {
            return Err(format!(
                "Cannot import incomplete multipart QR: captured {}/{} frames.",
                received_parts.len(),
                total_parts
            ));
        }
        ShareInspection::Ready { payload, .. } => payload,
    };

    match payload {
        SharedPayload::Chart { mut chart, .. } => {
            chart.id = None;
            let before: HashSet<String> = target_case_id
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .and_then(get_case)
                .map(|c| c.charts.iter().map(|c| c.id.clone()).collect())
                .unwrap_or_default();
            let case = if let Some(cid) = target_case_id.map(str::trim).filter(|s| !s.is_empty()) {
                upsert_case_chart(cid, chart)
            } else {
                let label = chart.label.clone();
                let cat = if chart.role == "event" {
                    "event"
                } else {
                    "person"
                };
                let pronouns = chart.pronouns.clone();
                create_case(
                    &label,
                    cat,
                    "Imported via PARABOLA QR",
                    vec!["qr-import".to_string()],
                    pronouns,
                    Some(chart),
                )
            }?;
            let created = case.charts.iter().filter(|c| !before.contains(&c.id)).map(|c| c.id.clone()).collect();
            Ok((case, created))
        }
        SharedPayload::Case {
            title,
            category,
            summary,
            mut tags,
            subject_pronouns,
            primary_chart_index,
            charts,
            notes,
            zr_pages,
            ..
        } => {
            if !tags.iter().any(|t| t == "qr-import") {
                tags.push("qr-import".to_string());
            }
            let mut chart_inputs = charts;
            for c in &mut chart_inputs {
                c.id = None;
            }

            let first_chart = if chart_inputs.is_empty() {
                None
            } else {
                Some(chart_inputs[0].clone())
            };
            let mut current = create_case(
                &title,
                &category,
                &summary,
                tags,
                subject_pronouns,
                first_chart,
            )?;

            let mut created_chart_ids: Vec<String> = Vec::with_capacity(chart_inputs.len());
            if let Some(c0) = current.charts.first() {
                created_chart_ids.push(c0.id.clone());
            }

            for ch in chart_inputs.into_iter().skip(1) {
                let prev_ids: HashSet<String> =
                    current.charts.iter().map(|c| c.id.clone()).collect();
                let updated = upsert_case_chart(&current.id, ch)?;
                if let Some(added) = updated.charts.iter().find(|c| !prev_ids.contains(&c.id)) {
                    created_chart_ids.push(added.id.clone());
                }
                current = updated;
            }

            if let Some(p_idx) = primary_chart_index {
                if let Some(pid) = created_chart_ids.get(p_idx).cloned() {
                    current = update_case_meta(&current.id, None, None, None, None, Some(pid))?;
                }
            }

            for note in notes {
                let linked = note
                    .linked_chart_index
                    .and_then(|idx| created_chart_ids.get(idx).cloned());
                current = upsert_case_note(
                    &current.id,
                    None,
                    &note.title,
                    &note.content,
                    linked,
                    note.pinned,
                )?;
            }

            for zp in zr_pages {
                if let Some(cid) = zp
                    .chart_index
                    .and_then(|idx| created_chart_ids.get(idx).cloned())
                    .or_else(|| created_chart_ids.first().cloned())
                {
                    current = save_case_zr_page(
                        &current.id,
                        None,
                        &zp.title,
                        &cid,
                        zp.lot_index,
                        &zp.lot_name,
                        zp.span_years,
                        zp.expanded_keys,
                        &zp.notes,
                    )?;
                }
            }

            Ok((current, created_chart_ids))
        }
    }
}

fn decode_qr_from_luma(luma: &GrayImage) -> Vec<String> {
    let mut prepared = PreparedImage::prepare(luma.clone());
    let grids = prepared.detect_grids();
    let mut found = Vec::new();
    let mut seen = HashSet::new();
    for grid in grids {
        if let Ok((_, content)) = grid.decode() {
            let trimmed = content.trim().to_string();
            if !trimmed.is_empty() && seen.insert(trimmed.clone()) {
                found.push(trimmed);
            }
        }
    }
    found
}

/// Decodes one or more QR codes from a PNG/JPEG/WebP image file on disk.
pub fn decode_qr_image_file(image_path: &str) -> Result<Vec<String>, String> {
    let trimmed = image_path.trim();
    if trimmed.is_empty() {
        return Err("image_path cannot be empty".to_string());
    }
    // Bound decode size so a huge or decompression-bomb image cannot exhaust memory.
    let mut reader = image::ImageReader::open(trimmed)
        .and_then(|r| r.with_guessed_format())
        .map_err(|e| format!("Failed to open image '{trimmed}': {e}"))?;
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(16_384);
    limits.max_image_height = Some(16_384);
    limits.max_alloc = Some(512 * 1024 * 1024);
    reader.limits(limits);
    let dyn_img: DynamicImage = reader
        .decode()
        .map_err(|e| format!("Failed to open image '{trimmed}': {e}"))?;

    let w = dyn_img.width();
    let h = dyn_img.height();
    let max_dim = w.max(h);
    let scaled = if max_dim > 1600 {
        dyn_img.resize(1600, 1600, FilterType::Triangle)
    } else {
        dyn_img
    };

    let luma = scaled.to_luma8();
    let direct = decode_qr_from_luma(&luma);
    if !direct.is_empty() {
        return Ok(direct);
    }

    // Retry inverted luminance so dark-background QR codes also decode reliably
    let mut inverted = luma;
    for px in inverted.pixels_mut() {
        px.0[0] = 255u8.saturating_sub(px.0[0]);
    }
    let inv_res = decode_qr_from_luma(&inverted);
    if !inv_res.is_empty() {
        return Ok(inv_res);
    }

    // Not a QR code: maybe a Chart Code. It becomes an ordinary chart share,
    // so every import path (camera, photo, CLI) takes it unchanged.
    if let Ok(data) = crate::chart_code::decode_image(&scaled) {
        let input = crate::chart_code::to_chart_input(&data, "From a Chart Code")?;
        let bundle = encode_chart_share_qr(None, None, Some(input))?;
        return Ok(bundle.frames.into_iter().map(|f| f.uri).collect());
    }

    Err("No readable QR code or Chart Code found in the selected image.".to_string())
}

/// Renders a QR frame as compact half-block Unicode characters for CLI output.
pub fn render_qr_unicode(frame: &QrFrameOut) -> String {
    let n = frame.size;
    let margin = 2isize;
    let total = n as isize + margin * 2;
    let is_dark = |x: isize, y: isize| -> bool {
        if x < margin || y < margin || x >= margin + n as isize || y >= margin + n as isize {
            return false;
        }
        let gx = (x - margin) as usize;
        let gy = (y - margin) as usize;
        frame
            .rows
            .get(gy)
            .and_then(|r| r.as_bytes().get(gx))
            .map(|b| *b == b'1')
            .unwrap_or(false)
    };

    let mut out = String::new();
    let mut y = 0isize;
    while y < total {
        for x in 0..total {
            let top = is_dark(x, y);
            let bot = is_dark(x, y + 1);
            let ch = match (top, bot) {
                (true, true) => '█',
                (true, false) => '▀',
                (false, true) => '▄',
                (false, false) => ' ',
            };
            out.push(ch);
        }
        out.push('\n');
        y += 2;
    }
    out
}

/// Visual theme specification for PARABOLA QR codes & share cards across CLI, Intent Bus, and GUI.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QrThemeSpec {
    pub id: String,
    pub name: String,
    pub category: String,
    pub tagline: String,
    pub card_bg_start_hex: String,
    pub card_bg_end_hex: String,
    pub card_accent_hex: String,
    pub card_text_hex: String,
    pub card_subtext_hex: String,
    pub plate_bg_hex: String,
    pub module_start_hex: String,
    pub module_end_hex: String,
    pub finder_hex: String,
    pub module_shape: String,
    pub finder_style: String,
}

/// Returns all built-in QR visual themes (Technical/Observatory, Mystical, Kawaii, Sophisticated, Botanical, Cyber).
pub fn get_qr_themes() -> Vec<QrThemeSpec> {
    const SPECS: &[(
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
        &str,
    )] = &[
        (
            "observatory",
            "Aphelion Observatory",
            "technical",
            "Obsidian telemetry & orbital reticle",
            "#070B12",
            "#0E1726",
            "#7CE0F4",
            "#EDF2FA",
            "#8E9BB5",
            "#F5FAFF",
            "#071326",
            "#102B5C",
            "#0D2554",
            "rounded",
            "rounded",
        ),
        (
            "mystical",
            "Astral Grimoire",
            "mystical",
            "Burnished gold sigils & celestial vault",
            "#0E0818",
            "#1B1030",
            "#E4BE6A",
            "#F9F1DF",
            "#C7B69C",
            "#FBF6EA",
            "#1C0E33",
            "#311652",
            "#240F3D",
            "faceted",
            "faceted",
        ),
        (
            "kawaii",
            "Starlight Kawaii",
            "kawaii",
            "Pastel clouds, sparkles & boba pearls",
            "#FFE4F2",
            "#E8DFFF",
            "#FF5C9E",
            "#4A153B",
            "#8A4F7D",
            "#FFFBFD",
            "#3B102B",
            "#591842",
            "#4A1235",
            "dots",
            "cushion",
        ),
        (
            "sophisticated",
            "Atelier Ivory",
            "sophisticated",
            "Warm gallery rag & champagne bronze hairline",
            "#F5EFE4",
            "#EAE0CE",
            "#8C6D3F",
            "#1C1917",
            "#575049",
            "#FCFBF7",
            "#181615",
            "#262220",
            "#122B23",
            "classic",
            "classic",
        ),
        (
            "celestial_botanical",
            "Solar Herbarium",
            "botanical",
            "Pressed laurels, sage & amber foil",
            "#10211A",
            "#1A3328",
            "#DDA15E",
            "#F6F1E3",
            "#B6C4B6",
            "#FBF7EE",
            "#10281E",
            "#1D3D2E",
            "#3D1E10",
            "organic",
            "leaf",
        ),
        (
            "cyber_prism",
            "Hyperion Synth",
            "cyber",
            "Neon prism HUD & synthwave vector grid",
            "#070512",
            "#160A2E",
            "#FF4FD8",
            "#F2EEFF",
            "#58F0FF",
            "#F7F5FF",
            "#120A3A",
            "#2B1061",
            "#1B0947",
            "cyber",
            "octagon",
        ),
    ];
    SPECS
        .iter()
        .map(
            |(id, name, cat, tag, bgs, bge, acc, txt, sub, plate, ms, me, fin, msh, fst)| {
                QrThemeSpec {
                    id: (*id).to_string(),
                    name: (*name).to_string(),
                    category: (*cat).to_string(),
                    tagline: (*tag).to_string(),
                    card_bg_start_hex: (*bgs).to_string(),
                    card_bg_end_hex: (*bge).to_string(),
                    card_accent_hex: (*acc).to_string(),
                    card_text_hex: (*txt).to_string(),
                    card_subtext_hex: (*sub).to_string(),
                    plate_bg_hex: (*plate).to_string(),
                    module_start_hex: (*ms).to_string(),
                    module_end_hex: (*me).to_string(),
                    finder_hex: (*fin).to_string(),
                    module_shape: (*msh).to_string(),
                    finder_style: (*fst).to_string(),
                }
            },
        )
        .collect()
}

/// Resolves a theme by id or category (case-insensitive), falling back to `"observatory"`.
pub fn resolve_qr_theme(theme_id: Option<&str>) -> QrThemeSpec {
    let all = get_qr_themes();
    if let Some(raw) = theme_id
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty())
    {
        if let Some(found) = all
            .iter()
            .find(|t| t.id.eq_ignore_ascii_case(&raw) || t.category.eq_ignore_ascii_case(&raw))
        {
            return found.clone();
        }
    }
    all.into_iter().next().expect("observatory theme")
}

fn parse_hex_rgb(hex: &str) -> [u8; 3] {
    let s = hex.trim().trim_start_matches('#');
    if s.len() >= 6 {
        if let (Ok(r), Ok(g), Ok(b)) = (
            u8::from_str_radix(&s[0..2], 16),
            u8::from_str_radix(&s[2..4], 16),
            u8::from_str_radix(&s[4..6], 16),
        ) {
            return [r, g, b];
        }
    }
    [0, 0, 0]
}

fn lerp_rgb(a: [u8; 3], b: [u8; 3], t: f32) -> [u8; 3] {
    let t = t.clamp(0.0, 1.0);
    [
        (a[0] as f32 + (b[0] as f32 - a[0] as f32) * t).round() as u8,
        (a[1] as f32 + (b[1] as f32 - a[1] as f32) * t).round() as u8,
        (a[2] as f32 + (b[2] as f32 - a[2] as f32) * t).round() as u8,
    ]
}

fn blend_rgba(img: &mut RgbaImage, x: i32, y: i32, rgb: [u8; 3], alpha: u8) {
    if x < 0 || y < 0 || x >= img.width() as i32 || y >= img.height() as i32 || alpha == 0 {
        return;
    }
    let px = img.get_pixel_mut(x as u32, y as u32);
    if alpha == 255 {
        *px = Rgba([rgb[0], rgb[1], rgb[2], 255]);
        return;
    }
    let a = alpha as f32 / 255.0;
    let inv = 1.0 - a;
    px.0[0] = (rgb[0] as f32 * a + px.0[0] as f32 * inv).round() as u8;
    px.0[1] = (rgb[1] as f32 * a + px.0[1] as f32 * inv).round() as u8;
    px.0[2] = (rgb[2] as f32 * a + px.0[2] as f32 * inv).round() as u8;
    px.0[3] = 255;
}

fn fill_rounded_rect_rgba(
    img: &mut RgbaImage,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    rgb: [u8; 3],
    alpha: u8,
) {
    let r = radius.min(w * 0.5).min(h * 0.5).max(0.0);
    let x0 = x.floor().max(0.0) as i32;
    let y0 = y.floor().max(0.0) as i32;
    let x1 = (x + w).ceil().min(img.width() as f32) as i32;
    let y1 = (y + h).ceil().min(img.height() as f32) as i32;
    for py in y0..y1 {
        let cy = py as f32 + 0.5;
        for px in x0..x1 {
            let cx = px as f32 + 0.5;
            let dx = if cx < x + r {
                x + r - cx
            } else if cx > x + w - r {
                cx - (x + w - r)
            } else {
                0.0
            };
            let dy = if cy < y + r {
                y + r - cy
            } else if cy > y + h - r {
                cy - (y + h - r)
            } else {
                0.0
            };
            if dx * dx + dy * dy <= r * r {
                blend_rgba(img, px, py, rgb, alpha);
            }
        }
    }
}

fn stroke_rounded_rect_rgba(
    img: &mut RgbaImage,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    stroke: f32,
    rgb: [u8; 3],
    alpha: u8,
) {
    let r = radius.min(w * 0.5).min(h * 0.5).max(0.0);
    let x0 = (x - stroke).floor().max(0.0) as i32;
    let y0 = (y - stroke).floor().max(0.0) as i32;
    let x1 = (x + w + stroke).ceil().min(img.width() as f32) as i32;
    let y1 = (y + h + stroke).ceil().min(img.height() as f32) as i32;
    let half_t = stroke * 0.5;
    for py in y0..y1 {
        let cy = py as f32 + 0.5;
        for px in x0..x1 {
            let cx = px as f32 + 0.5;
            let qx = (cx - (x + w * 0.5)).abs() - (w * 0.5 - r);
            let qy = (cy - (y + h * 0.5)).abs() - (h * 0.5 - r);
            let dist = qx.max(0.0).hypot(qy.max(0.0)) + qx.max(qy).min(0.0) - r;
            if dist.abs() <= half_t {
                blend_rgba(img, px, py, rgb, alpha);
            }
        }
    }
}

fn draw_line_rgba(
    img: &mut RgbaImage,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    thickness: f32,
    rgb: [u8; 3],
    alpha: u8,
) {
    let steps = ((x1 - x0).hypot(y1 - y0) * 1.5).ceil().max(1.0) as i32;
    let r = (thickness * 0.5).max(0.5);
    for i in 0..=steps {
        let t = i as f32 / steps as f32;
        let cx = x0 + (x1 - x0) * t;
        let cy = y0 + (y1 - y0) * t;
        fill_circle_rgba(img, cx, cy, r, rgb, alpha);
    }
}

fn fill_circle_rgba(img: &mut RgbaImage, cx: f32, cy: f32, r: f32, rgb: [u8; 3], alpha: u8) {
    let x0 = (cx - r).floor().max(0.0) as i32;
    let y0 = (cy - r).floor().max(0.0) as i32;
    let x1 = (cx + r).ceil().min(img.width() as f32) as i32;
    let y1 = (cy + r).ceil().min(img.height() as f32) as i32;
    let r2 = r * r;
    for py in y0..y1 {
        let dy = (py as f32 + 0.5) - cy;
        for px in x0..x1 {
            let dx = (px as f32 + 0.5) - cx;
            if dx * dx + dy * dy <= r2 {
                blend_rgba(img, px, py, rgb, alpha);
            }
        }
    }
}

fn draw_ring_rgba(
    img: &mut RgbaImage,
    cx: f32,
    cy: f32,
    r: f32,
    thickness: f32,
    rgb: [u8; 3],
    alpha: u8,
) {
    let outer = r + thickness * 0.5;
    let inner = (r - thickness * 0.5).max(0.0);
    let x0 = (cx - outer).floor().max(0.0) as i32;
    let y0 = (cy - outer).floor().max(0.0) as i32;
    let x1 = (cx + outer).ceil().min(img.width() as f32) as i32;
    let y1 = (cy + outer).ceil().min(img.height() as f32) as i32;
    for py in y0..y1 {
        let dy = (py as f32 + 0.5) - cy;
        for px in x0..x1 {
            let dx = (px as f32 + 0.5) - cx;
            let d = dx.hypot(dy);
            if d >= inner && d <= outer {
                blend_rgba(img, px, py, rgb, alpha);
            }
        }
    }
}

fn draw_sparkle_rgba(img: &mut RgbaImage, cx: f32, cy: f32, r: f32, rgb: [u8; 3], alpha: u8) {
    let x0 = (cx - r).floor().max(0.0) as i32;
    let y0 = (cy - r).floor().max(0.0) as i32;
    let x1 = (cx + r).ceil().min(img.width() as f32) as i32;
    let y1 = (cy + r).ceil().min(img.height() as f32) as i32;
    for py in y0..y1 {
        let dy = ((py as f32 + 0.5) - cy).abs() / r.max(1.0);
        for px in x0..x1 {
            let dx = ((px as f32 + 0.5) - cx).abs() / r.max(1.0);
            if (dx.sqrt() + dy.sqrt()) <= 1.0 {
                blend_rgba(img, px, py, rgb, alpha);
            }
        }
    }
}

/// Renders a QR frame with 24-bit ANSI truecolor styling and theme-specific Unicode frame ornaments.
pub fn render_qr_unicode_themed(
    frame: &QrFrameOut,
    title: &str,
    hash8: &str,
    theme_id: Option<&str>,
) -> String {
    let theme = resolve_qr_theme(theme_id);
    let accent = parse_hex_rgb(&theme.card_accent_hex);
    let mod_rgb = parse_hex_rgb(&theme.module_start_hex);
    let plate_rgb = parse_hex_rgb(&theme.plate_bg_hex);
    let use_ansi = std::env::var_os("NO_COLOR").is_none();

    let (glyph_l, glyph_r, border_ch) = match theme.id.as_str() {
        "mystical" => ("✦ ☽", "☾ ✦", '═'),
        "kawaii" => ("♡ ✧", "✧ ♡", '·'),
        "sophisticated" => ("◆", "◆", '─'),
        "celestial_botanical" => ("✿ ❦", "❦ ✿", '─'),
        "cyber_prism" => ("◈ ▸", "◂ ◈", '━'),
        _ => ("⌖", "⌖", '─'),
    };

    let mut out = String::new();
    let rule: String = std::iter::repeat(border_ch).take(frame.size + 4).collect();
    if use_ansi {
        out.push_str(&format!(
            "\x1b[38;2;{};{};{}m{glyph_l} {} [{}] • {} • #{hash8} {glyph_r}\n{rule}\x1b[0m\n",
            accent[0], accent[1], accent[2], title, theme.name, theme.category
        ));
    } else {
        out.push_str(&format!(
            "{glyph_l} {} [{}] • {} • #{hash8} {glyph_r}\n{rule}\n",
            title, theme.name, theme.category
        ));
    }

    let matrix_ascii = render_qr_unicode(frame);
    if use_ansi {
        let fg_seq = format!("\x1b[38;2;{};{};{}m", mod_rgb[0], mod_rgb[1], mod_rgb[2]);
        let bg_seq = format!(
            "\x1b[48;2;{};{};{}m",
            plate_rgb[0], plate_rgb[1], plate_rgb[2]
        );
        for line in matrix_ascii.lines() {
            out.push_str(&bg_seq);
            out.push_str(&fg_seq);
            out.push_str(line);
            out.push_str("\x1b[0m\n");
        }
        out.push_str(&format!(
            "\x1b[38;2;{};{};{}m{rule}\x1b[0m\n",
            accent[0], accent[1], accent[2]
        ));
    } else {
        out.push_str(&matrix_ascii);
        out.push_str(&format!("{rule}\n"));
    }
    out
}

/// Renders a themed `880×960` PNG card (`plate_bg` + bespoke ornaments + themed modules/finders)
/// directly from Rust, verified readable by `decode_qr_image_file` (`rqrr`) and mobile scanners.
pub fn render_qr_themed_png_file(
    bundle: &ShareQrBundle,
    frame_index: usize,
    theme_id: Option<&str>,
    output_path: &str,
) -> Result<String, String> {
    let theme = resolve_qr_theme(theme_id);
    render_qr_themed_png_with_spec(bundle, frame_index, &theme, output_path)
}

pub fn render_qr_themed_png_with_spec(
    bundle: &ShareQrBundle,
    frame_index: usize,
    theme: &QrThemeSpec,
    output_path: &str,
) -> Result<String, String> {
    let trimmed_out = output_path.trim();
    if trimmed_out.is_empty() {
        return Err("output_path cannot be empty".to_string());
    }
    let frame = bundle
        .frames
        .get(frame_index.min(bundle.frames.len().saturating_sub(1)))
        .ok_or_else(|| "Share bundle contains no QR frames".to_string())?;
    if frame.rows.is_empty() || frame.size == 0 {
        return Err("Selected QR frame matrix is empty".to_string());
    }
    let width = 960u32;
    let height = 1040u32;
    let bg_start = parse_hex_rgb(&theme.card_bg_start_hex);
    let bg_end = parse_hex_rgb(&theme.card_bg_end_hex);
    let accent = parse_hex_rgb(&theme.card_accent_hex);
    let subtext = parse_hex_rgb(&theme.card_subtext_hex);
    let plate_rgb = parse_hex_rgb(&theme.plate_bg_hex);
    let mod_start = parse_hex_rgb(&theme.module_start_hex);
    let mod_end = parse_hex_rgb(&theme.module_end_hex);
    let finder_rgb = parse_hex_rgb(&theme.finder_hex);

    let mut img = RgbaImage::new(width, height);
    for (y, row) in img.enumerate_rows_mut() {
        let rgb = lerp_rgb(bg_start, bg_end, y as f32 / (height - 1) as f32);
        for (_, _, px) in row {
            *px = Rgba([rgb[0], rgb[1], rgb[2], 255]);
        }
    }

    // Double ornamental frame + theme-specific vector accents outside the QR plate
    fill_rounded_rect_rgba(&mut img, 24.0, 24.0, 912.0, 992.0, 34.0, accent, 14);
    stroke_rounded_rect_rgba(&mut img, 24.0, 24.0, 912.0, 992.0, 34.0, 3.0, accent, 140);
    stroke_rounded_rect_rgba(&mut img, 36.0, 36.0, 888.0, 968.0, 26.0, 1.5, accent, 72);

    match theme.id.as_str() {
        "mystical" => {
            draw_ring_rgba(&mut img, 480.0, 520.0, 442.0, 2.0, accent, 64);
            draw_ring_rgba(&mut img, 480.0, 520.0, 458.0, 1.2, subtext, 48);
            for cx in [78.0, 882.0] {
                for cy in [64.0, 976.0] {
                    draw_sparkle_rgba(&mut img, cx, cy, 16.0, accent, 210);
                }
            }
            fill_circle_rgba(&mut img, 480.0, 62.0, 15.0, accent, 220);
            fill_circle_rgba(&mut img, 488.0, 59.0, 13.0, bg_start, 255);
            draw_sparkle_rgba(&mut img, 442.0, 62.0, 11.0, accent, 210);
            draw_sparkle_rgba(&mut img, 518.0, 62.0, 11.0, accent, 210);
            draw_sparkle_rgba(&mut img, 480.0, 972.0, 16.0, accent, 215);
        }
        "kawaii" => {
            for (cx, cy, r) in [
                (96.0, 62.0, 18.0),
                (116.0, 56.0, 22.0),
                (136.0, 62.0, 18.0),
                (824.0, 62.0, 18.0),
                (844.0, 56.0, 22.0),
                (864.0, 62.0, 18.0),
            ] {
                fill_circle_rgba(&mut img, cx, cy, r, plate_rgb, 210);
            }
            for cx in [190.0, 480.0, 770.0] {
                draw_sparkle_rgba(&mut img, cx, 62.0, 13.0, accent, 220);
                draw_sparkle_rgba(&mut img, cx, 972.0, 12.0, accent, 210);
            }
            fill_circle_rgba(&mut img, 450.0, 972.0, 7.0, accent, 200);
            fill_circle_rgba(&mut img, 510.0, 972.0, 7.0, accent, 200);
        }
        "sophisticated" => {
            for (cx, cy, dx, dy) in [
                (48.0, 52.0, 18.0, 18.0),
                (912.0, 52.0, -18.0, 18.0),
                (48.0, 988.0, 18.0, -18.0),
                (912.0, 988.0, -18.0, -18.0),
            ] {
                draw_line_rgba(&mut img, cx, cy, cx + dx, cy, 1.8, accent, 175);
                draw_line_rgba(&mut img, cx, cy, cx, cy + dy, 1.8, accent, 175);
            }
            draw_line_rgba(&mut img, 128.0, 64.0, 832.0, 64.0, 1.5, accent, 135);
            draw_line_rgba(&mut img, 128.0, 972.0, 832.0, 972.0, 1.5, accent, 135);
        }
        "celestial_botanical" => {
            fill_circle_rgba(&mut img, 480.0, 62.0, 11.0, accent, 210);
            for dx in [-46.0, -24.0, 24.0, 46.0] {
                fill_circle_rgba(
                    &mut img,
                    480.0 + dx,
                    62.0 + (dx.abs() * 0.08),
                    7.0,
                    accent,
                    180,
                );
                fill_circle_rgba(
                    &mut img,
                    480.0 + dx,
                    972.0 - (dx.abs() * 0.08),
                    7.0,
                    accent,
                    180,
                );
            }
            for (cx, cy) in [(70.0, 62.0), (890.0, 62.0), (70.0, 974.0), (890.0, 974.0)] {
                fill_rounded_rect_rgba(&mut img, cx - 10.0, cy - 5.0, 20.0, 10.0, 5.0, accent, 190);
            }
        }
        "cyber_prism" => {
            for col in 0..10 {
                let bx = 88.0 + col as f32 * 87.0;
                draw_line_rgba(
                    &mut img,
                    bx,
                    938.0,
                    480.0 + (bx - 480.0) * 1.45,
                    1010.0,
                    1.5,
                    subtext,
                    125,
                );
            }
            draw_line_rgba(&mut img, 64.0, 960.0, 896.0, 960.0, 1.5, accent, 140);
            draw_line_rgba(&mut img, 64.0, 984.0, 896.0, 984.0, 1.5, accent, 140);
            draw_line_rgba(&mut img, 58.0, 62.0, 170.0, 62.0, 3.0, subtext, 220);
            draw_line_rgba(&mut img, 790.0, 62.0, 902.0, 62.0, 3.0, accent, 220);
        }
        _ => {
            draw_ring_rgba(&mut img, 480.0, 520.0, 442.0, 1.5, accent, 70);
            draw_line_rgba(&mut img, 58.0, 62.0, 130.0, 62.0, 2.0, accent, 160);
            draw_line_rgba(&mut img, 830.0, 62.0, 902.0, 62.0, 2.0, accent, 160);
            draw_line_rgba(&mut img, 58.0, 972.0, 130.0, 972.0, 2.0, accent, 160);
            draw_line_rgba(&mut img, 830.0, 972.0, 902.0, 972.0, 2.0, accent, 160);
        }
    }

    // Light QR backing plate (opaque & high-contrast with generous 5-module bright quiet zone)
    let plate_x = 80.0f32;
    let plate_y = 112.0f32;
    let plate_side = 800.0f32;
    fill_rounded_rect_rgba(
        &mut img,
        plate_x - 3.0,
        plate_y - 3.0,
        plate_side + 6.0,
        plate_side + 6.0,
        28.0,
        accent,
        70,
    );
    fill_rounded_rect_rgba(
        &mut img, plate_x, plate_y, plate_side, plate_side, 24.0, plate_rgb, 255,
    );

    let dim = frame.size;
    let cell = (plate_side / (dim as f32 + 8.0)).floor().max(4.0);
    let matrix_side = dim as f32 * cell;
    let ox = (plate_x + (plate_side - matrix_side) * 0.5).floor();
    let oy = (plate_y + (plate_side - matrix_side) * 0.5).floor();

    let is_dark_cell = |gx: i32, gy: i32| -> bool {
        if gx < 0 || gy < 0 || gx >= dim as i32 || gy >= dim as i32 {
            return false;
        }
        frame
            .rows
            .get(gy as usize)
            .and_then(|r| r.as_bytes().get(gx as usize))
            .map(|b| *b == b'1')
            .unwrap_or(false)
    };

    let is_finder_cell = |gx: usize, gy: usize| -> bool {
        (gx < 7 && gy < 7)
            || (gx >= dim.saturating_sub(7) && gy < 7)
            || (gx < 7 && gy >= dim.saturating_sub(7))
    };

    // Paint the 3 finder eyes with symmetrical outer corners so quirc/rqrr homography stays locked
    let finders = [
        (0usize, 0usize),
        (dim.saturating_sub(7), 0usize),
        (0usize, dim.saturating_sub(7)),
    ];
    for (fx, fy) in finders {
        let ex0 = ox + fx as f32 * cell;
        let ey0 = oy + fy as f32 * cell;
        let ex1 = ex0 + 7.0 * cell;
        let ey1 = ey0 + 7.0 * cell;
        let px0 = ex0.floor() as i32;
        let py0 = ey0.floor() as i32;
        let px1 = ex1.ceil() as i32;
        let py1 = ey1.ceil() as i32;
        for py in py0..py1 {
            let ly = (py as f32 + 0.5 - ey0) / cell;
            for px in px0..px1 {
                let lx = (px as f32 + 0.5 - ex0) / cell;
                let dx = (lx - 3.5).abs();
                let dy = (ly - 3.5).abs();
                let cheb = dx.max(dy);
                // Keep outer 7x7 capstone corners sharp for perspective homography;
                // stylize inner hole boundary & 3x3 core per theme.
                let in_ring = if cheb >= 2.5 && cheb <= 3.5 {
                    true
                } else if cheb > 1.5 && cheb < 2.5 {
                    match theme.finder_style.as_str() {
                        "rounded" => dx > 2.05 && dy > 2.05 && (dx - 2.05).hypot(dy - 2.05) > 0.45,
                        "cushion" => dx > 1.65 && dy > 1.65 && (dx - 1.65).hypot(dy - 1.65) > 0.85,
                        "faceted" | "octagon" => (dx + dy) > 4.45,
                        "leaf" => {
                            let inner_leaf_tl =
                                lx < 2.45 && ly < 2.45 && (lx - 2.45).hypot(ly - 2.45) > 1.45;
                            let inner_leaf_br =
                                lx > 4.55 && ly > 4.55 && (lx - 4.55).hypot(ly - 4.55) > 1.45;
                            inner_leaf_tl || inner_leaf_br
                        }
                        _ => false,
                    }
                } else {
                    false
                };
                let in_core = if cheb <= 1.5 {
                    match theme.finder_style.as_str() {
                        "rounded" => (dx - 1.15).max(0.0).hypot((dy - 1.15).max(0.0)) <= 0.35,
                        "cushion" => (dx - 1.05).max(0.0).hypot((dy - 1.05).max(0.0)) <= 0.45,
                        "faceted" | "octagon" => (dx + dy) <= 2.65,
                        "leaf" => {
                            !((lx < 2.55 && ly < 2.55 && (lx - 2.55).hypot(ly - 2.55) > 0.48)
                                || (lx > 4.45 && ly > 4.45 && (lx - 4.45).hypot(ly - 4.45) > 0.48))
                        }
                        _ => true,
                    }
                } else {
                    false
                };
                if in_ring || in_core {
                    img.put_pixel(
                        px as u32,
                        py as u32,
                        Rgba([finder_rgb[0], finder_rgb[1], finder_rgb[2], 255]),
                    );
                }
            }
        }
    }

    // Paint data modules outside finder patterns
    let px_start = ox.floor().max(0.0) as i32;
    let py_start = oy.floor().max(0.0) as i32;
    let px_end = (ox + matrix_side).ceil().min(width as f32) as i32;
    let py_end = (oy + matrix_side).ceil().min(height as f32) as i32;

    for py in py_start..py_end {
        let gy_f = (py as f32 + 0.5 - oy) / cell;
        let gy = gy_f.floor() as i32;
        if gy < 0 || gy >= dim as i32 {
            continue;
        }
        let v = (gy_f - gy as f32) - 0.5;
        for px in px_start..px_end {
            let gx_f = (px as f32 + 0.5 - ox) / cell;
            let gx = gx_f.floor() as i32;
            if gx < 0 || gx >= dim as i32 {
                continue;
            }
            if is_finder_cell(gx as usize, gy as usize) || !is_dark_cell(gx, gy) {
                continue;
            }
            let u = (gx_f - gx as f32) - 0.5;
            let has_bridge = |hw: f32, hh: f32| {
                let bh = v.abs() <= hw
                    && ((u < 0.0 && is_dark_cell(gx - 1, gy))
                        || (u > 0.0 && is_dark_cell(gx + 1, gy)));
                let bv = u.abs() <= hh
                    && ((v < 0.0 && is_dark_cell(gx, gy - 1))
                        || (v > 0.0 && is_dark_cell(gx, gy + 1)));
                bh || bv
            };
            let filled = match theme.module_shape.as_str() {
                "dots" => {
                    ((u.abs() - 0.22).max(0.0).hypot((v.abs() - 0.22).max(0.0)) <= 0.26)
                        || has_bridge(0.42, 0.42)
                }
                "rounded" => {
                    ((u.abs() - 0.22).max(0.0).hypot((v.abs() - 0.22).max(0.0)) <= 0.26)
                        || has_bridge(0.44, 0.44)
                }
                "faceted" => {
                    (u.abs() <= 0.48 && v.abs() <= 0.48 && (u.abs() + v.abs()) <= 0.88)
                        || has_bridge(0.28, 0.28)
                }
                "organic" => {
                    let round_tl = u < -0.18 && v < -0.18 && (u + 0.18).hypot(v + 0.18) > 0.30;
                    let round_br = u > 0.18 && v > 0.18 && (u - 0.18).hypot(v - 0.18) > 0.30;
                    (u.abs() <= 0.47 && v.abs() <= 0.47 && !round_tl && !round_br)
                        || has_bridge(0.26, 0.26)
                }
                "cyber" => {
                    (u.abs() <= 0.46 && v.abs() <= 0.44 && (u.abs() + v.abs()) <= 0.84)
                        || has_bridge(0.36, 0.32)
                }
                _ => true,
            };
            if filled {
                let grad_t = (gx + gy) as f32 / (2 * dim).max(1) as f32;
                let rgb = lerp_rgb(mod_start, mod_end, grad_t);
                img.put_pixel(px as u32, py as u32, Rgba([rgb[0], rgb[1], rgb[2], 255]));
            }
        }
    }

    if let Some(parent) = std::path::Path::new(trimmed_out).parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create PNG directory: {e}"))?;
        }
    }
    img.save(trimmed_out)
        .map_err(|e| format!("Failed to save themed QR PNG '{trimmed_out}': {e}"))?;
    Ok(trimmed_out.to_string())
}

#[cfg(test)]
mod tests {
    #[test]
    fn oversized_bundle_is_refused_and_themes_exist() {
        let p = std::env::temp_dir().join(format!("big_{}.parabola", std::process::id()));
        std::fs::File::create(&p).unwrap().set_len(MAX_BUNDLE_BYTES + 1).unwrap();
        let r = read_bundle_file_text(p.to_str().unwrap());
        let _ = std::fs::remove_file(&p);
        assert!(r.unwrap_err().contains("96 MB"));
        assert!(!get_qr_themes().is_empty());
    }

    use super::*;
    use std::fs;
    use std::sync::{Mutex, OnceLock};

    #[test]
    fn photo_import_reads_chart_codes_like_qr_codes() {
        // Chart-code sample: 1990-03-03 15:30 UT, Madurai.
        let chart_code_sample = || crate::chart_code::ChartCodeData {
            jd_ut: 2447954.1458333335,
            time_known: true,
            lat: Some(9.93),
            lon: Some(78.12),
            hsys: "W".into(),
        };
        let dir = std::env::temp_dir().join(format!("parabola_cc_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("code.png");
        crate::chart_code::rasterize(
            &crate::chart_code::encode(&chart_code_sample()).unwrap(),
            480,
            true,
        )
        .save(&path)
        .unwrap();
        let uris = decode_qr_image_file(path.to_str().unwrap()).unwrap();
        let insp = inspect_share_payload(&uris).unwrap();
        let v = serde_json::to_value(&insp).unwrap().to_string();
        assert!(v.contains("From a Chart Code"), "{v}");
        let _ = std::fs::remove_dir_all(dir);
    }

    static VAULT_TEST_LOCK: OnceLock<Mutex<()>> = OnceLock::new();

    fn render_frame_to_png_bytes_image(frame: &QrFrameOut, scale: u32, quiet: u32) -> GrayImage {
        let size = frame.size as u32;
        let img_dim = (size + quiet * 2) * scale;
        let mut img = GrayImage::from_pixel(img_dim, img_dim, image::Luma([255u8]));
        for (ry, row) in frame.rows.iter().enumerate() {
            for (rx, b) in row.bytes().enumerate() {
                if b == b'1' {
                    let x0 = (rx as u32 + quiet) * scale;
                    let y0 = (ry as u32 + quiet) * scale;
                    for dy in 0..scale {
                        for dx in 0..scale {
                            img.put_pixel(x0 + dx, y0 + dy, image::Luma([0u8]));
                        }
                    }
                }
            }
        }
        img
    }

    #[test]
    fn single_chart_qr_image_and_import_round_trip() {
        let _guard = VAULT_TEST_LOCK
            .get_or_init(|| Mutex::new(()))
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let tmp =
            std::env::temp_dir().join(format!("parabola_share_single_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("cases")).unwrap();
        unsafe {
            std::env::set_var("PARABOLA_VAULT_DIR", &tmp);
        }

        let input = CaseChartInput {
            id: None,
            label: "Ada Lovelace".to_string(),
            role: "natal".to_string(),
            pronouns: Some("she/her".to_string()),
            year: 1815,
            month: Some(12),
            day: Some(10),
            time_type: "EXACT".to_string(),
            time_str: Some("13:00:00".to_string()),
            location_name: Some("London, UK".to_string()),
            timezone: Some("Europe/London".to_string()),
            lat: Some(51.5074),
            lon: Some(-0.1278),
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            ..Default::default()
        };

        let bundle = encode_chart_share_qr(None, None, Some(input)).unwrap();
        assert!(!bundle.is_multipart);
        assert_eq!(bundle.frames.len(), 1);
        assert!(bundle.primary_uri.starts_with("parabola://v1/s/"));

        let qr_path = tmp.join("chart_qr.png");
        let img = render_frame_to_png_bytes_image(&bundle.frames[0], 6, 4);
        img.save(&qr_path).unwrap();

        let decoded = decode_qr_image_file(qr_path.to_str().unwrap()).unwrap();
        assert_eq!(decoded, vec![bundle.primary_uri.clone()]);

        let imported = import_share_payload(&decoded, None).unwrap();
        assert_eq!(imported.title, "Ada Lovelace");
        assert_eq!(imported.charts.len(), 1);
        assert_eq!(imported.charts[0].year, 1815);
        assert_eq!(imported.charts[0].month, Some(12));
        assert_eq!(imported.charts[0].day, Some(10));
        assert!(imported.charts[0].received_settings.is_some());
        assert!(!imported.charts[0].prefer_user_defaults);

        // Verify Unicode rendering outputs non-empty block matrix
        let ascii = render_qr_unicode(&bundle.frames[0]);
        assert!(ascii.contains('█') || ascii.contains('▀'));

        unsafe {
            std::env::remove_var("PARABOLA_VAULT_DIR");
        }
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn multipart_case_qr_reassembly_tamper_and_vault_import() {
        let _guard = VAULT_TEST_LOCK
            .get_or_init(|| Mutex::new(()))
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let tmp = std::env::temp_dir().join(format!("parabola_share_multi_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("cases")).unwrap();
        unsafe {
            std::env::set_var("PARABOLA_VAULT_DIR", &tmp);
        }

        // Build a rich multi-chart, multi-note Case exceeding 1200 compressed base64url chars
        let long_notes: Vec<SharedNote> = (0..12)
            .map(|i| SharedNote {
                title: format!("Research Note #{i} — Planetary Period & Fixed Star Analysis"),
                content: format!(
                    "Investigation item {i}: detailed astrological note analyzing heliacal risings, zodiacal releasing peaks, lunar nodes, mutual receptions, and declination parallels at timestamp index {i} ({:x}). Additional distinctive entropy: {}.",
                    i * 7919 + 104729,
                    format!("signal_{}_arc_{}", i * 313, i * 997).repeat(4)
                ),
                linked_chart_index: Some(i % 2),
                pinned: i == 0,
            })
            .collect();

        let payload = SharedPayload::Case {
            title: "Multipart Synastry Dossier".to_string(),
            category: "relationship".to_string(),
            summary: "Full case sharing verification with linked charts, notes, and ZR pages"
                .to_string(),
            tags: vec!["synastry".to_string(), "research".to_string()],
            subject_pronouns: None,
            primary_chart_index: Some(1),
            charts: vec![
                CaseChartInput {
                    id: None,
                    label: "Subject Alpha".to_string(),
                    role: "natal".to_string(),
                    pronouns: None,
                    year: 1992,
                    month: Some(4),
                    day: Some(10),
                    time_type: "EXACT".to_string(),
                    time_str: Some("09:30:00".to_string()),
                    location_name: Some("Boston, MA".to_string()),
                    timezone: Some("America/New_York".to_string()),
                    lat: Some(42.3601),
                    lon: Some(-71.0589),
                    hsys: "W".to_string(),
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    ..Default::default()
                },
                CaseChartInput {
                    id: None,
                    label: "Subject Beta Sparse".to_string(),
                    role: "partner".to_string(),
                    pronouns: None,
                    year: 1995,
                    month: Some(11),
                    day: None,
                    time_type: "UNKNOWN".to_string(),
                    time_str: None,
                    location_name: None,
                    timezone: None,
                    lat: None,
                    lon: None,
                    hsys: "W".to_string(),
                    sidereal_ayanamsa: None,
                    sidereal_config: None,
                    ..Default::default()
                },
            ],
            notes: long_notes,
            zr_pages: vec![SharedZrPage {
                title: "Eros Peak Period".to_string(),
                chart_index: Some(0),
                lot_index: 2,
                lot_name: "Eros".to_string(),
                span_years: 90.0,
                expanded_keys: vec!["L1:3".to_string()],
                notes: "Check Taurus peak window".to_string(),
            }],
            omitted_media_count: 3,
            exported_utc: Utc::now().to_rfc3339(),
        };

        let bundle = encode_payload_to_qr_bundle(&payload).unwrap();
        assert!(bundle.is_multipart, "Expected multipart QR bundle");
        assert!(bundle.frames.len() >= 2);
        assert_eq!(bundle.omitted_media_count, 3);

        // Missing last frame -> Incomplete
        let partial: Vec<String> = bundle.frames[..bundle.frames.len() - 1]
            .iter()
            .map(|f| f.uri.clone())
            .collect();
        let insp_partial = inspect_share_payload(&partial).unwrap();
        match insp_partial {
            ShareInspection::Incomplete {
                received_parts,
                total_parts,
                ..
            } => {
                assert_eq!(received_parts.len(), bundle.frames.len() - 1);
                assert_eq!(total_parts, bundle.frames.len());
            }
            other => panic!("Expected Incomplete, got {other:?}"),
        }

        // Tamper hash -> error
        let mut tampered: Vec<String> = bundle.frames.iter().map(|f| f.uri.clone()).collect();
        tampered[0] = tampered[0].replacen(&bundle.hash8, "deadbeef", 1);
        assert!(inspect_share_payload(&tampered).is_err());

        // Out-of-order full frames -> Ready + Vault Import preserves links!
        let mut reversed: Vec<String> = bundle.frames.iter().rev().map(|f| f.uri.clone()).collect();
        reversed.push("Extra unrelated caption text".to_string());
        let imported = import_share_payload(&reversed, None).unwrap();
        assert_eq!(imported.title, "Multipart Synastry Dossier");
        assert_eq!(imported.charts.len(), 2);
        assert_eq!(imported.notes.len(), 12);
        assert_eq!(imported.zr_pages.len(), 1);
        assert_eq!(imported.zr_pages[0].lot_name, "Eros");
        assert!(imported.primary_chart_id.is_some());
        let primary = imported
            .charts
            .iter()
            .find(|c| Some(&c.id) == imported.primary_chart_id.as_ref())
            .unwrap();
        assert_eq!(primary.label, "Subject Beta Sparse");

        // Re-encode via encode_case_share_qr
        let re_encoded = encode_case_share_qr(&imported.id, true, false).unwrap();
        assert_eq!(re_encoded.title, "Multipart Synastry Dossier");

        unsafe {
            std::env::remove_var("PARABOLA_VAULT_DIR");
        }
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn all_six_qr_themes_render_and_decode_round_trip() {
        let _guard = VAULT_TEST_LOCK
            .get_or_init(|| Mutex::new(()))
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let tmp =
            std::env::temp_dir().join(format!("parabola_share_themes_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(&tmp).unwrap();

        let input = CaseChartInput {
            id: None,
            label: "Themed QR Test".to_string(),
            role: "natal".to_string(),
            pronouns: None,
            year: 2002,
            month: Some(7),
            day: Some(19),
            time_type: "EXACT".to_string(),
            time_str: Some("08:15:00".to_string()),
            location_name: Some("Paris, France".to_string()),
            timezone: Some("Europe/Paris".to_string()),
            lat: Some(48.8566),
            lon: Some(2.3522),
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            ..Default::default()
        };
        let bundle = encode_chart_share_qr(None, None, Some(input)).unwrap();
        let themes = get_qr_themes();
        assert_eq!(themes.len(), 6);

        let mut failures = Vec::new();
        for theme in &themes {
            let ansi = render_qr_unicode_themed(
                &bundle.frames[0],
                &bundle.title,
                &bundle.hash8,
                Some(&theme.id),
            );
            assert!(ansi.contains(&theme.name));
            assert!(ansi.contains('█') || ansi.contains('▀'));

            let out_png = tmp.join(format!("qr_{}.png", theme.id));
            let saved =
                render_qr_themed_png_file(&bundle, 0, Some(&theme.id), out_png.to_str().unwrap())
                    .unwrap();
            match decode_qr_image_file(&saved) {
                Ok(decoded) => {
                    assert!(
                        decoded.contains(&bundle.primary_uri),
                        "Theme '{}' decoded unexpected payload {:?}",
                        theme.id,
                        decoded
                    );
                }
                Err(e) => {
                    failures.push(format!("Theme '{}' FAILED: {e}", theme.id));
                }
            }
        }
        assert!(
            failures.is_empty(),
            "Theme decode failures: {:#?}",
            failures
        );

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn parabola_bundle_file_round_trip_and_blake3_verification() {
        let _guard = VAULT_TEST_LOCK
            .get_or_init(|| Mutex::new(()))
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let tmp = std::env::temp_dir().join(format!("parabola_bundle_file_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("cases")).unwrap();
        unsafe {
            std::env::set_var("PARABOLA_VAULT_DIR", &tmp);
        }

        let created = create_case(
            "AirDrop Bundle Case",
            "investigation",
            "Bundle file round-trip test",
            vec!["bundle".to_string()],
            None,
            Some(CaseChartInput {
                id: None,
                label: "Bundle Natal".to_string(),
                role: "natal".to_string(),
                pronouns: None,
                year: 1995,
                month: Some(3),
                day: Some(21),
                time_type: "EXACT".to_string(),
                time_str: Some("06:30:00".to_string()),
                location_name: Some("London, UK".to_string()),
                timezone: Some("Europe/London".to_string()),
                lat: Some(51.5074),
                lon: Some(-0.1278),
                hsys: "W".to_string(),
                sidereal_ayanamsa: None,
                sidereal_config: None,
                ..Default::default()
            }),
        )
        .unwrap();

        let bundle_path = tmp.join("airdrop_export.parabola");
        let (saved_path, exported_title, hash8) = export_share_bundle_file(
            Some(&created.id),
            None,
            None,
            true,
            true,
            bundle_path.to_str().unwrap(),
        )
        .unwrap();
        assert_eq!(exported_title, "AirDrop Bundle Case");
        assert_eq!(hash8.len(), 8);

        let inspected = inspect_share_bundle_file(&saved_path).unwrap();
        match inspected {
            ShareInspection::Ready {
                kind,
                title,
                chart_count,
                ..
            } => {
                assert_eq!(kind, "case");
                assert_eq!(title, "AirDrop Bundle Case");
                assert_eq!(chart_count, 1);
            }
            other => panic!("Expected Ready bundle inspection, got {other:?}"),
        }

        let imported = import_share_bundle_file(&saved_path, None).unwrap();
        assert_ne!(imported.id, created.id);
        assert_eq!(imported.title, "AirDrop Bundle Case");
        assert_eq!(imported.charts.len(), 1);

        // Tamper hash8 -> must fail verification
        let raw = fs::read_to_string(&saved_path).unwrap();
        let tampered = raw.replacen(&hash8, "deadbeef", 1);
        let tampered_path = tmp.join("tampered.parabola");
        fs::write(&tampered_path, tampered).unwrap();
        assert!(inspect_share_bundle_file(tampered_path.to_str().unwrap()).is_err());

        unsafe {
            std::env::remove_var("PARABOLA_VAULT_DIR");
        }
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn chart_photos_travel_by_move_bundle_lan_and_backup() {
        let _guard = VAULT_TEST_LOCK
            .get_or_init(|| Mutex::new(()))
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let tmp = std::env::temp_dir().join(format!("parabola_photo_routes_{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        fs::create_dir_all(tmp.join("cases")).unwrap();
        unsafe {
            std::env::set_var("PARABOLA_VAULT_DIR", &tmp);
        }
        let root = crate::cases::resolve_vault_cases_dir();
        let chart = |label: &str| CaseChartInput {
            label: label.to_string(),
            role: "natal".to_string(),
            year: 1990,
            month: Some(1),
            day: Some(2),
            time_type: "NOON".to_string(),
            ..Default::default()
        };
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==";
        let photo_bytes = |case: &crate::cases::InvestigationCase, chart_id: &str| {
            let p = case.charts.iter().find(|c| c.id == chart_id).and_then(|c| c.photo.clone())?;
            crate::cases::read_case_media_bytes_in_dir(&root, &case.id, &p.media_id).ok().map(|(_, b)| (p.alt_text, b))
        };

        let a = create_case("Ada", "person", "", vec![], None, Some(chart("Ada"))).unwrap();
        let ada = a.charts[0].id.clone();
        let a = crate::cases::attach_case_media_bytes_in_dir(&root, &a.id, "ada.png", png, "").unwrap();
        let media = a.media[0].id.clone();
        let a = crate::cases::set_chart_photo_in_dir(&root, &a.id, &ada, Some(&media), "Ada smiling").unwrap();
        let (_, original) = photo_bytes(&a, &ada).unwrap();

        // 1. Move to another case: the photo is copied into the new case's media.
        let b = create_case("Other", "person", "", vec![], None, None).unwrap();
        let copied = crate::cases::move_chart_between_cases_in_dir(&root, &a.id, &ada, &b.id, true).unwrap();
        let (alt, bytes) = photo_bytes(&copied.target_case, &copied.chart.id).expect("moved chart keeps its photo");
        assert_eq!((alt.as_str(), &bytes), ("Ada smiling", &original));

        // 2. Bundle (Quick Share / AirDrop): single chart and whole case; opt-out sends none.
        for (chart_id, expect_photo) in [(Some(ada.as_str()), true), (None, true)] {
            let path = tmp.join("ada.parabola");
            export_share_bundle_file_with_photos(Some(&a.id), chart_id, None, true, true, true, path.to_str().unwrap()).unwrap();
            let imported = import_share_bundle_file(path.to_str().unwrap(), None).unwrap();
            let got = photo_bytes(&imported, &imported.charts[0].id);
            assert_eq!(got.is_some(), expect_photo);
            assert_eq!(got.unwrap().1, original);
        }
        let path = tmp.join("no_photo.parabola");
        export_share_bundle_file_with_photos(Some(&a.id), Some(&ada), None, true, true, false, path.to_str().unwrap()).unwrap();
        assert!(!fs::read_to_string(&path).unwrap().contains("dataBase64"));
        let imported = import_share_bundle_file(path.to_str().unwrap(), None).unwrap();
        assert!(imported.charts[0].photo.is_none());

        // 3. LAN handoff: the sender fills the photo in and drops its local ids.
        let handoff = crate::lan_sync::LanDocumentHandoff {
            kind: "chart_handoff".to_string(),
            open_immediately: false,
            target_case_id: None,
            title: None,
            filename: None,
            chart: Some(crate::cases::record_to_chart_input(&a.charts[0])),
            calculation: None,
            bundle_inputs: None,
            content_base64: None,
            photo: None,
            source_case_id: Some(a.id.clone()),
            source_chart_id: Some(ada.clone()),
        };
        let wire = crate::lan_sync::prepare_outgoing_handoff_in_root(&tmp, &handoff);
        assert!(wire.photo.is_some() && wire.source_case_id.is_none() && wire.source_chart_id.is_none());
        let other = std::env::temp_dir().join(format!("parabola_photo_routes_peer_{}", std::process::id()));
        let _ = fs::remove_dir_all(&other);
        let got = crate::lan_sync::ingest_lan_document_handoff_in_root(&other, &wire).unwrap();
        let peer_case = crate::cases::get_case_in_dir(&other.join("cases"), got.case_id.as_deref().unwrap()).unwrap();
        let p = peer_case.charts[0].photo.clone().expect("LAN receiver gets the photo");
        assert_eq!(p.alt_text, "Ada smiling");
        let _ = fs::remove_dir_all(&other);

        // 4. Chart-scoped backup: the chart's photo, and only it, comes along.
        let a = crate::cases::attach_case_media_bytes_in_dir(&root, &a.id, "private.png", png, "").unwrap();
        let backup = tmp.join("ada.parabola-backup");
        crate::backup::create_vault_backup_with_options_in_root(
            &tmp,
            Some(backup.to_str().unwrap()),
            Some("Ada only"),
            Some(true),
            None,
            Some(crate::backup::BackupScope { case_ids: vec![a.id.clone()], chart_ids: vec![ada.clone()], ..Default::default() }),
            None,
        )
        .unwrap();
        let fresh = std::env::temp_dir().join(format!("parabola_photo_routes_restore_{}", std::process::id()));
        let _ = fs::remove_dir_all(&fresh);
        fs::create_dir_all(&fresh).unwrap();
        crate::backup::restore_vault_backup_with_auth_in_root(&fresh, backup.to_str().unwrap(), crate::backup::RestoreMode::Merge, None, None).unwrap();
        let restored = crate::cases::get_case_in_dir(&fresh.join("cases"), &a.id).unwrap();
        assert_eq!(restored.media.len(), 1, "only the photo, not the case's other media");
        let p = restored.charts.iter().find(|c| c.id == ada).and_then(|c| c.photo.clone()).unwrap();
        let (_, b) = crate::cases::read_case_media_bytes_in_dir(&fresh.join("cases"), &a.id, &p.media_id).unwrap();
        assert_eq!(b, original);
        let _ = fs::remove_dir_all(&fresh);

        unsafe {
            std::env::remove_var("PARABOLA_VAULT_DIR");
        }
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn encode_text_qr_matrix_produces_square_bitmatrix() {
        let frame = encode_text_qr_matrix("http://192.168.1.10:43123/").unwrap();
        assert_eq!(frame.index, 1);
        assert_eq!(frame.total, 1);
        assert_eq!(frame.uri, "http://192.168.1.10:43123/");
        assert!(frame.size >= 21);
        assert_eq!(frame.rows.len(), frame.size);
        assert!(
            frame
                .rows
                .iter()
                .all(|r| r.len() == frame.size && r.chars().all(|c| c == '0' || c == '1'))
        );
        assert!(encode_text_qr_matrix("   ").is_err());
    }
}
