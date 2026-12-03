//! Screen-Reader Astrological Narrator & 12-Hour Clock-Face Wheel Navigation.
//!
//! Converts numeric degrees, Unicode zodiac/aspect/Planet symbols, lunar phase
//! glyphs, dignities, houses, lots, and spatial wheel coordinates into clear,
//! natural spoken English optimized for TalkBack, VoiceOver, Orca, and NVDA.

use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::analysis::{
    AnalyzedAspect, AnalyzedLot, AnalyzedPlanet, FullChartAnalysis,
    compute_full_chart_analysis_with_sidereal,
};
use crate::bodies::DEFAULT_BODY_IDS;
use crate::cases::get_case_in_dir;
use crate::sparse::{SparseChartAnalysis, SparseChartQuery, compute_sparse_chart};
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum NarrationVerbosity {
    Concise,
    #[default]
    Standard,
    Detailed,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AccessibilityPreferences {
    #[serde(default)]
    pub screen_reader_optimized: bool,
    #[serde(default)]
    pub verbosity: NarrationVerbosity,
    #[serde(default = "default_true_pref")]
    pub clock_face_wheel_navigation: bool,
    #[serde(default = "default_true_pref")]
    pub announce_time_winding: bool,
    #[serde(default)]
    pub reduce_motion: bool,
    #[serde(default = "default_text_scale")]
    pub large_text_scale: f64,
    #[serde(default)]
    pub always_show_aspect_patterns: bool,
    /// "system" (follow the OS contrast setting), "on" or "off".
    #[serde(default = "default_system")]
    pub high_visibility: String,
    /// "default" (Varela Round), "system" (platform font) or "intel_one_mono".
    #[serde(default = "default_reading_font")]
    pub reading_font: String,
    /// Enlarges every UI element, 1.0..=1.6.
    #[serde(default = "default_text_scale")]
    pub display_scale: f64,
    /// "system" (the device's 12/24-hour setting), "h12" or "h24".
    #[serde(default = "default_system")]
    pub clock_format: String,
}

fn default_system() -> String {
    "system".to_string()
}

fn default_reading_font() -> String {
    "default".to_string()
}

fn default_true_pref() -> bool {
    true
}

fn default_text_scale() -> f64 {
    1.0
}

impl Default for AccessibilityPreferences {
    fn default() -> Self {
        Self {
            screen_reader_optimized: false,
            verbosity: NarrationVerbosity::Standard,
            clock_face_wheel_navigation: true,
            announce_time_winding: true,
            reduce_motion: false,
            large_text_scale: 1.0,
            always_show_aspect_patterns: false,
            high_visibility: default_system(),
            reading_font: default_reading_font(),
            display_scale: 1.0,
            clock_format: default_system(),
        }
    }
}

impl AccessibilityPreferences {
    pub fn sanitized(mut self) -> Self {
        if !self.large_text_scale.is_finite() {
            self.large_text_scale = 1.0;
        }
        self.large_text_scale = self.large_text_scale.clamp(0.85, 2.0);
        if !self.display_scale.is_finite() {
            self.display_scale = 1.0;
        }
        self.display_scale = self.display_scale.clamp(1.0, 1.6);
        if !["system", "on", "off"].contains(&self.high_visibility.as_str()) {
            self.high_visibility = default_system();
        }
        if !["default", "system", "intel_one_mono"].contains(&self.reading_font.as_str()) {
            self.reading_font = default_reading_font();
        }
        if !["system", "h12", "h24"].contains(&self.clock_format.as_str()) {
            self.clock_format = default_system();
        }
        self
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClockFaceSectorNarration {
    pub clock_hour: u8,
    pub clock_label: String,
    pub occupants: Vec<String>,
    pub summary: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartScreenReaderNarration {
    pub chart_title: String,
    pub utc_datetime: String,
    pub zodiac_label: String,
    pub house_system_label: String,
    pub has_houses: bool,
    pub headline: String,
    pub big_three_summary: String,
    pub angular_axes: Vec<String>,
    pub element_and_modality_summary: String,
    pub wheel_clock_walkthrough: Vec<ClockFaceSectorNarration>,
    pub planet_narrations: Vec<String>,
    pub house_narrations: Vec<String>,
    pub aspect_narrations: Vec<String>,
    pub lot_narrations: Vec<String>,
    pub full_spoken_script: String,
}

/// Converts a degree-in-sign (`deg`, `min`, `sec`) into spoken English without
/// raw degree/prime punctuation that screen readers may skip or misread.
pub fn format_spoken_sign_position(
    lon_deg: f64,
    sign_name: &str,
    deg: u8,
    min: u8,
    sec: u8,
    verbosity: NarrationVerbosity,
) -> String {
    let sign = if sign_name.trim().is_empty() {
        sign_name_from_lon(lon_deg)
    } else {
        sign_name
    };
    let deg_word = if deg == 1 { "degree" } else { "degrees" };
    let min_word = if min == 1 { "minute" } else { "minutes" };
    let sec_word = if sec == 1 { "second" } else { "seconds" };
    match verbosity {
        NarrationVerbosity::Concise => format!("{deg} {deg_word} {sign}"),
        NarrationVerbosity::Standard => format!("{deg} {deg_word} {min} {min_word} {sign}"),
        NarrationVerbosity::Detailed => {
            format!("{deg} {deg_word}, {min} {min_word}, and {sec} {sec_word} {sign}")
        }
    }
}

pub fn ordinal_house(n: u8) -> String {
    match n {
        1 => "1st House".to_string(),
        2 => "2nd House".to_string(),
        3 => "3rd House".to_string(),
        4..=20 => format!("{n}th House"),
        _ => format!("House {n}"),
    }
}

pub fn sign_name_from_lon(lon_deg: f64) -> &'static str {
    let idx = ((lon_deg.rem_euclid(360.0)) / 30.0).floor() as usize % 12;
    SIGN_NAMES[idx]
}

fn sign_dms_from_lon(lon_deg: f64) -> (&'static str, u8, u8, u8) {
    if !lon_deg.is_finite() {
        return (SIGN_NAMES[0], 0, 0, 0);
    }
    let total_sec = ((lon_deg.rem_euclid(360.0) * 3600.0).round() as u32) % (360 * 3600);
    let sign_idx = (total_sec / (30 * 3600)) as usize;
    let in_sign = total_sec % (30 * 3600);
    let rem = in_sign % 3600;
    (SIGN_NAMES[sign_idx], (in_sign / 3600) as u8, (rem / 60) as u8, (rem % 60) as u8)
}

fn format_spoken_lon(lon_deg: f64, verbosity: NarrationVerbosity) -> String {
    let (sign, deg, min, sec) = sign_dms_from_lon(lon_deg);
    format_spoken_sign_position(lon_deg, sign, deg, min, sec, verbosity)
}

fn house_system_spoken_name(hsys: &str) -> &'static str {
    match hsys.trim().chars().next().unwrap_or('W') {
        'W' => "Whole Sign houses",
        'P' => "Placidus houses",
        'K' => "Koch houses",
        'R' => "Regiomontanus houses",
        'C' => "Campanus houses",
        'E' => "Equal houses",
        'O' => "Porphyry houses",
        'B' => "Alcabitius houses",
        'M' => "Morinus houses",
        'T' => "Topocentric houses",
        'V' => "Vehlow Equal houses",
        _ => "astrological houses",
    }
}

/// Maps an ecliptic longitude onto a 12-hour analog clock face matching the
/// visual chart wheel (`Ascendant = 9 o'clock`, `Top/Midheaven ≈ 12 o'clock`,
/// `Descendant = 3 o'clock`, `Bottom/IC ≈ 6 o'clock`).
pub fn lon_to_wheel_clock_hour(lon_deg: f64, asc_anchor_lon: f64) -> u8 {
    let delta = (asc_anchor_lon - lon_deg).rem_euclid(360.0);
    let steps = ((delta / 30.0).round() as u32) % 12;
    (((9 + steps - 1) % 12) + 1) as u8
}

fn clock_hour_landmark(clock_hour: u8, has_houses: bool) -> String {
    if !has_houses {
        return match clock_hour {
            9 => "9 o'clock (Zero degrees Aries reference, left horizon)".to_string(),
            12 => "12 o'clock (Top of dial)".to_string(),
            3 => "3 o'clock (Zero degrees Libra opposite, right side)".to_string(),
            6 => "6 o'clock (Bottom of dial)".to_string(),
            _ => format!("{clock_hour} o'clock"),
        };
    }
    match clock_hour {
        9 => "9 o'clock (Ascendant and Rising Horizon, left side)".to_string(),
        12 => "12 o'clock (Top of Chart, Midheaven meridian sector)".to_string(),
        3 => "3 o'clock (Descendant and Setting Horizon, right side)".to_string(),
        6 => "6 o'clock (Bottom of Chart, Imum Coeli meridian sector)".to_string(),
        h if h >= 10 && h <= 11 => format!("{h} o'clock (Upper-left diurnal sky)"),
        h if h >= 1 && h <= 2 => format!("{h} o'clock (Upper-right diurnal sky)"),
        h if h >= 4 && h <= 5 => format!("{h} o'clock (Lower-right subterranean sky)"),
        h => format!("{h} o'clock (Lower-left subterranean sky)"),
    }
}

fn format_spoken_orb(orb_deg: f64, verbosity: NarrationVerbosity) -> String {
    let abs_orb = orb_deg.abs();
    let mut deg = abs_orb.floor() as u32;
    let mut min = ((abs_orb - deg as f64) * 60.0).round() as u32;
    if min >= 60 {
        min = 0;
        deg += 1;
    }
    let deg_word = if deg == 1 { "degree" } else { "degrees" };
    let min_word = if min == 1 { "minute" } else { "minutes" };
    match verbosity {
        NarrationVerbosity::Concise => format!("{deg} {deg_word}"),
        NarrationVerbosity::Standard | NarrationVerbosity::Detailed => {
            format!("{deg} {deg_word} {min} {min_word}")
        }
    }
}

fn dignity_spoken(dignity: Option<&str>) -> Option<String> {
    let raw = dignity?.trim();
    if raw.is_empty() {
        return None;
    }
    Some(match raw {
        "Domicile" | "Ruler" => "in Domicile".to_string(),
        "Exaltation" => "in Exaltation".to_string(),
        "Detriment" => "in Detriment".to_string(),
        "Fall" => "in Fall".to_string(),
        other => format!("with dignity {other}"),
    })
}

fn summarize_elements_and_modalities<'a>(signs: impl Iterator<Item = &'a str>) -> String {
    let (mut fire, mut earth, mut air, mut water) = (0usize, 0usize, 0usize, 0usize);
    let (mut cardinal, mut fixed, mut mutable) = (0usize, 0usize, 0usize);

    for sign in signs {
        match sign {
            "Aries" | "Leo" | "Sagittarius" => fire += 1,
            "Taurus" | "Virgo" | "Capricorn" => earth += 1,
            "Gemini" | "Libra" | "Aquarius" => air += 1,
            "Cancer" | "Scorpio" | "Pisces" => water += 1,
            _ => {}
        }
        match sign {
            "Aries" | "Cancer" | "Libra" | "Capricorn" => cardinal += 1,
            "Taurus" | "Leo" | "Scorpio" | "Aquarius" => fixed += 1,
            "Gemini" | "Virgo" | "Sagittarius" | "Pisces" => mutable += 1,
            _ => {}
        }
    }

    format!(
        "Elemental balance: {fire} Fire, {earth} Earth, {air} Air, {water} Water. Modality balance: {cardinal} Cardinal, {fixed} Fixed, {mutable} Mutable."
    )
}

fn format_planet_sentence(
    p: &AnalyzedPlanet,
    has_houses: bool,
    asc_anchor: f64,
    include_clock: bool,
    verbosity: NarrationVerbosity,
) -> String {
    let mut parts = Vec::new();
    let mut title = p.name.clone();
    if p.is_retrograde {
        title.push_str(" Retrograde");
    }
    if p.is_out_of_bounds {
        title.push_str(" Out of Bounds");
    }
    let pos = format_spoken_sign_position(p.lon, &p.sign_name, p.deg, p.min, p.sec, verbosity);
    parts.push(format!("{title} at {pos}"));

    if has_houses && p.house > 0 {
        parts.push(format!("in the {}", ordinal_house(p.house)));
    }
    if include_clock {
        let hour = lon_to_wheel_clock_hour(p.lon, asc_anchor);
        parts.push(format!("at {hour} o'clock on the wheel"));
    }
    if let Some(dig) = dignity_spoken(p.dignity.as_deref()) {
        parts.push(dig);
    }
    if verbosity == NarrationVerbosity::Detailed {
        if let Some(nak) = &p.nakshatra {
            if let Some(pada) = p.nakshatra_pada {
                parts.push(format!("in Nakshatra {nak} Pada {pada}"));
            } else {
                parts.push(format!("in Nakshatra {nak}"));
            }
        }
        let dir = if p.speed_lon < 0.0 {
            "retrograde"
        } else {
            "direct"
        };
        parts.push(format!(
            "daily speed {:.2} degrees per day {dir}",
            p.speed_lon.abs()
        ));
    }
    parts.join(", ")
}

fn build_clock_walkthrough<'a>(
    items: impl Iterator<Item = (String, f64)>,
    asc_anchor: f64,
    has_houses: bool,
) -> Vec<ClockFaceSectorNarration> {
    const CLOCK_ORDER: [u8; 12] = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
    let mut buckets: [Vec<String>; 13] = Default::default();
    for (desc, lon) in items {
        let h = lon_to_wheel_clock_hour(lon, asc_anchor).clamp(1, 12) as usize;
        buckets[h].push(desc);
    }

    CLOCK_ORDER
        .iter()
        .map(|&hour| {
            let label = clock_hour_landmark(hour, has_houses);
            let occ = buckets[hour as usize].clone();
            let summary = if occ.is_empty() {
                format!("{label}: unoccupied.")
            } else {
                format!("{label}: {}.", occ.join("; "))
            };
            ClockFaceSectorNarration {
                clock_hour: hour,
                clock_label: label,
                occupants: occ,
                summary,
            }
        })
        .collect()
}

fn build_aspect_sentences(
    aspects: &[AnalyzedAspect],
    verbosity: NarrationVerbosity,
) -> Vec<String> {
    let mut sorted = aspects.to_vec();
    sorted.sort_by(|a, b| {
        a.orb_deg
            .abs()
            .partial_cmp(&b.orb_deg.abs())
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    let limit = match verbosity {
        NarrationVerbosity::Concise => 6,
        NarrationVerbosity::Standard => 14,
        NarrationVerbosity::Detailed => sorted.len(),
    };
    sorted
        .into_iter()
        .take(limit)
        .map(|a| {
            let motion = if a.is_applying { "applying" } else { "separating" };
            format!(
                "{} {} {}, orb {}, {}",
                a.body_a,
                a.aspect_name,
                a.body_b,
                format_spoken_orb(a.orb_deg, verbosity),
                motion
            )
        })
        .collect()
}

fn build_lot_sentences(lots: &[AnalyzedLot], has_houses: bool, verbosity: NarrationVerbosity) -> Vec<String> {
    lots.iter()
        .map(|l| {
            let pos =
                format_spoken_sign_position(l.lon, &l.sign_name, l.deg, l.min, l.sec, verbosity);
            if has_houses && l.house > 0 {
                format!(
                    "Lot of {} at {pos}, in the {}",
                    l.name,
                    ordinal_house(l.house)
                )
            } else {
                format!("Lot of {} at {pos}", l.name)
            }
        })
        .collect()
}

fn format_luminary_brief(
    planets: &[AnalyzedPlanet],
    name: &str,
    verbosity: NarrationVerbosity,
) -> String {
    planets
        .iter()
        .find(|p| p.name == name)
        .map(|p| {
            let pos = format_spoken_sign_position(p.lon, &p.sign_name, p.deg, p.min, p.sec, verbosity);
            if p.house > 0 {
                format!("{name} at {pos} in the {}", ordinal_house(p.house))
            } else {
                format!("{name} at {pos}")
            }
        })
        .unwrap_or_else(|| format!("{name} placement unavailable"))
}

#[allow(clippy::too_many_arguments)]
fn assemble_chart_narration<'a>(
    chart_title: &str,
    utc_datetime: String,
    zodiac_label: String,
    house_system_label: String,
    has_houses: bool,
    headline: String,
    big_three_summary: String,
    angular_axes: Vec<String>,
    sign_names: impl Iterator<Item = &'a str>,
    clock_entries: impl Iterator<Item = (String, f64)>,
    asc_anchor: f64,
    include_clock_face: bool,
    planet_narrations: Vec<String>,
    house_narrations: Vec<String>,
    aspect_narrations: Vec<String>,
    lots: &[AnalyzedLot],
    verbosity: NarrationVerbosity,
    is_sparse: bool,
) -> ChartScreenReaderNarration {
    let element_and_modality_summary = summarize_elements_and_modalities(sign_names);
    let lot_narrations = build_lot_sentences(lots, has_houses, verbosity);
    let wheel_clock_walkthrough = if include_clock_face {
        build_clock_walkthrough(clock_entries, asc_anchor, has_houses)
    } else {
        Vec::new()
    };
    let full_spoken_script = if is_sparse {
        [
            headline.clone(),
            big_three_summary.clone(),
            element_and_modality_summary.clone(),
            format!("Planets: {}.", planet_narrations.join(". ")),
            if aspect_narrations.is_empty() {
                "No tight major aspects recorded.".to_string()
            } else {
                format!("Aspects: {}.", aspect_narrations.join(". "))
            },
        ]
        .join("\n\n")
    } else {
        let mut parts = vec![
            headline.clone(),
            big_three_summary.clone(),
            element_and_modality_summary.clone(),
        ];
        if !planet_narrations.is_empty() {
            parts.push(format!("Planets: {}.", planet_narrations.join(". ")));
        }
        if !aspect_narrations.is_empty() {
            parts.push(format!("Major aspects: {}.", aspect_narrations.join(". ")));
        }
        if include_clock_face {
            let occ: Vec<String> = wheel_clock_walkthrough
                .iter()
                .filter(|s| !s.occupants.is_empty())
                .map(|s| s.summary.clone())
                .collect();
            if !occ.is_empty() {
                parts.push(format!(
                    "Clockwise chart wheel tour starting from twelve o'clock: {}",
                    occ.join(" ")
                ));
            }
        }
        if !lot_narrations.is_empty() {
            parts.push(format!("Hermetic Lots: {}.", lot_narrations.join(". ")));
        }
        parts.join("\n\n")
    };
    ChartScreenReaderNarration {
        chart_title: chart_title.to_string(),
        utc_datetime,
        zodiac_label,
        house_system_label,
        has_houses,
        headline,
        big_three_summary,
        angular_axes,
        element_and_modality_summary,
        wheel_clock_walkthrough,
        planet_narrations,
        house_narrations,
        aspect_narrations,
        lot_narrations,
        full_spoken_script,
    }
}

/// Converts a complete [`FullChartAnalysis`] into an accessible screen-reader narration.
pub fn build_chart_narration(
    analysis: &FullChartAnalysis,
    chart_title: &str,
    verbosity: NarrationVerbosity,
    include_clock_face: bool,
) -> ChartScreenReaderNarration {
    let sect_word = if analysis.is_day_chart {
        "Day chart (Sun above the horizon)"
    } else {
        "Night chart (Sun below the horizon)"
    };
    let hsys_label = house_system_spoken_name(&analysis.hsys).to_string();
    let headline = format!(
        "{chart_title}. Calculated for {}, using {} zodiac and {hsys_label}. {sect_word}.",
        analysis.utc_datetime, analysis.zodiac_mode
    );

    let sun_part = format_luminary_brief(&analysis.planets, "Sun", verbosity);
    let moon_part = format_luminary_brief(&analysis.planets, "Moon", verbosity);
    let asc_pos = format_spoken_lon(analysis.asc, verbosity);
    let mc_pos = format_spoken_lon(analysis.mc, verbosity);
    let big_three_summary = format!(
        "Core placements: {sun_part}; {moon_part}; and Ascendant rising at {asc_pos}, with Midheaven at {mc_pos}."
    );

    let angular_axes = vec![
        format!("Ascendant (9 o'clock horizon) at {asc_pos}"),
        format!("Midheaven (upper meridian near 12 o'clock) at {mc_pos}"),
        format!("Descendant (3 o'clock setting horizon) at {}", format_spoken_lon(analysis.dsc, verbosity)),
        format!("Imum Coeli (lower meridian near 6 o'clock) at {}", format_spoken_lon(analysis.ic, verbosity)),
    ];

    let planet_narrations: Vec<String> = analysis
        .planets
        .iter()
        .map(|p| format_planet_sentence(p, true, analysis.asc, include_clock_face, verbosity))
        .collect();

    let house_narrations: Vec<String> = if analysis.cusps.len() >= 13 {
        (1..=12u8)
            .map(|h| {
                let cusp = analysis.cusps[h as usize];
                let occ: Vec<String> = analysis
                    .planets
                    .iter()
                    .filter(|p| p.house == h)
                    .map(|p| p.name.clone())
                    .collect();
                let cusp_pos = format_spoken_lon(cusp, verbosity);
                if occ.is_empty() {
                    format!("{} begins at {cusp_pos}.", ordinal_house(h))
                } else {
                    format!(
                        "{} begins at {cusp_pos}, containing {}.",
                        ordinal_house(h),
                        occ.join(", ")
                    )
                }
            })
            .collect()
    } else {
        Vec::new()
    };

    let aspect_narrations = build_aspect_sentences(&analysis.aspects, verbosity);
    assemble_chart_narration(
        chart_title,
        analysis.utc_datetime.clone(),
        analysis.zodiac_mode.clone(),
        hsys_label,
        true,
        headline,
        big_three_summary,
        angular_axes,
        analysis.planets.iter().take(10).map(|p| p.sign_name.as_str()),
        analysis.planets.iter().map(|p| {
            let rx = if p.is_retrograde { " Retrograde" } else { "" };
            let pos = format_spoken_sign_position(
                p.lon, &p.sign_name, p.deg, p.min, p.sec, NarrationVerbosity::Concise,
            );
            (format!("{}{} ({pos})", p.name, rx), p.lon)
        }),
        analysis.asc,
        include_clock_face,
        planet_narrations,
        house_narrations,
        aspect_narrations,
        &analysis.lots,
        verbosity,
        false,
    )
}

/// Converts a [`SparseChartAnalysis`] (including houseless / unknown birth time charts)
/// into an accessible screen-reader narration explaining uncertainty spans honestly.
pub fn build_sparse_chart_narration(
    sparse: &SparseChartAnalysis,
    chart_title: &str,
    verbosity: NarrationVerbosity,
    include_clock_face: bool,
) -> ChartScreenReaderNarration {
    let hsys_label = if sparse.has_houses {
        house_system_spoken_name(&sparse.hsys).to_string()
    } else {
        "Houseless dial (no Ascendant or House cusps calculated)".to_string()
    };

    let headline = if sparse.has_houses {
        format!(
            "{chart_title}. Calculated for {}, using {} zodiac and {hsys_label}.",
            sparse.date_display, sparse.zodiac_mode
        )
    } else {
        format!(
            "{chart_title}. Calculated for {}, using {} zodiac. {}",
            sparse.date_display, sparse.zodiac_mode, sparse.uncertainty_note
        )
    };

    let asc_anchor = sparse.asc.unwrap_or(0.0);
    let big_three_summary = if sparse.has_houses {
        format!(
            "Ascendant at {}. {}",
            format_spoken_lon(sparse.asc.unwrap_or(0.0), verbosity),
            sparse.uncertainty_note
        )
    } else {
        let moon_note = sparse
            .planets
            .iter()
            .find(|p| p.name == "Moon")
            .map(|m| {
                if m.uncertainty_span_deg > 1.0 && !m.possible_signs.is_empty() {
                    format!(
                        "Moon spans {:.1} degrees across the date window, possibly in {}",
                        m.uncertainty_span_deg,
                        m.possible_signs.join(" or ")
                    )
                } else {
                    format!(
                        "Moon near {}",
                        format_spoken_sign_position(m.lon, &m.sign_name, m.deg, m.min, m.sec, verbosity)
                    )
                }
            })
            .unwrap_or_default();
        format!(
            "No rising sign or house cusps are assigned because exact birth time or location is omitted. {moon_note}."
        )
    };

    let angular_axes = if sparse.has_houses {
        let mut axes = Vec::new();
        if let Some(asc) = sparse.asc {
            axes.push(format!("Ascendant (9 o'clock horizon) at {}", format_spoken_lon(asc, verbosity)));
        }
        if let Some(mc) = sparse.mc {
            axes.push(format!("Midheaven (near 12 o'clock) at {}", format_spoken_lon(mc, verbosity)));
        }
        axes
    } else {
        vec!["Houses unavailable: dial oriented naturally with Zero degrees Aries at 9 o'clock.".to_string()]
    };

    let planet_narrations: Vec<String> = sparse
        .planets
        .iter()
        .map(|p| {
            let mut parts = Vec::new();
            let title = if p.is_retrograde {
                format!("{} Retrograde", p.name)
            } else {
                p.name.clone()
            };
            let pos = format_spoken_sign_position(p.lon, &p.sign_name, p.deg, p.min, p.sec, verbosity);
            if p.uncertainty_span_deg > 0.8 && !p.possible_signs.is_empty() {
                parts.push(format!(
                    "{title} centered near {pos}, with {:.1} degrees of time uncertainty across {}",
                    p.uncertainty_span_deg,
                    p.possible_signs.join(" or ")
                ));
            } else {
                parts.push(format!("{title} at {pos}"));
            }
            if sparse.has_houses && p.house > 0 {
                parts.push(format!("in the {}", ordinal_house(p.house)));
            }
            if include_clock_face {
                parts.push(format!(
                    "at {} o'clock on the wheel",
                    lon_to_wheel_clock_hour(p.lon, asc_anchor)
                ));
            }
            parts.join(", ")
        })
        .collect();

    let aspect_narrations: Vec<String> = sparse
        .aspects
        .iter()
        .take(12)
        .map(|a| {
            let certainty = if a.certain {
                "certain across the entire time window"
            } else {
                "time-sensitive across the window"
            };
            format!(
                "{} {} {}, orb {}, {certainty}",
                a.body_a,
                a.aspect_name,
                a.body_b,
                format_spoken_orb(a.orb_deg, verbosity)
            )
        })
        .collect();

    assemble_chart_narration(
        chart_title,
        sparse.date_display.clone(),
        sparse.zodiac_mode.clone(),
        hsys_label,
        sparse.has_houses,
        headline,
        big_three_summary,
        angular_axes,
        sparse.planets.iter().take(10).map(|p| p.sign_name.as_str()),
        sparse.planets.iter().map(|p| {
            let pos = format_spoken_sign_position(
                p.lon, &p.sign_name, p.deg, p.min, p.sec, NarrationVerbosity::Concise,
            );
            (format!("{} ({pos})", p.name), p.lon)
        }),
        asc_anchor,
        include_clock_face,
        planet_narrations,
        Vec::new(),
        aspect_narrations,
        &sparse.lots,
        verbosity,
        true,
    )
}

pub fn narrate_chart_at(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    chart_title: Option<&str>,
    verbosity: NarrationVerbosity,
    include_clock_face: bool,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&laminar_one::sidereal::SiderealConfig>,
) -> Result<ChartScreenReaderNarration, String> {
    let analysis = compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        DEFAULT_BODY_IDS,
    )?;
    let title = chart_title
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("Astrological Chart");
    Ok(build_chart_narration(
        &analysis,
        title,
        verbosity,
        include_clock_face,
    ))
}

pub(crate) fn narrate_case_chart_in_dir(
    cases_dir: &Path,
    case_id: &str,
    chart_id: Option<&str>,
    verbosity: NarrationVerbosity,
    include_clock_face: bool,
) -> Result<ChartScreenReaderNarration, String> {
    let case_data = get_case_in_dir(cases_dir, case_id)
        .ok_or_else(|| format!("Case '{case_id}' not found"))?;
    let chart = if let Some(cid) = chart_id {
        case_data
            .charts
            .iter()
            .find(|c| c.id == cid)
            .ok_or_else(|| format!("Chart '{cid}' not found in case '{case_id}'"))?
    } else {
        case_data
            .charts
            .first()
            .ok_or_else(|| format!("Case '{case_id}' has no saved charts"))?
    };

    if chart.has_houses
        && chart.date_precision == "exact_date"
        && let (Some(lat), Some(lon)) = (chart.lat, chart.lon)
    {
        return narrate_chart_at(
            chart.jd_ut,
            lat,
            lon,
            &chart.hsys,
            Some(&chart.label),
            verbosity,
            include_clock_face,
            chart.sidereal_ayanamsa,
            chart.sidereal_config.as_ref(),
        );
    }

    let query = SparseChartQuery {
        year: chart.year,
        month: chart.month,
        day: chart.day,
        time_type: chart.time_type.clone(),
        time_str: chart.time_str.clone(),
        location_name: chart.location_name.clone(),
        lat: chart.lat,
        lon: chart.lon,
        timezone: chart.timezone.clone(),
        hsys: chart.hsys.clone(),
        sidereal_ayanamsa: chart.sidereal_ayanamsa,
        sidereal_config: chart.sidereal_config.clone(),
        body_ids: DEFAULT_BODY_IDS.to_vec(),
    };
    let sparse = compute_sparse_chart(&query);
    Ok(build_sparse_chart_narration(
        &sparse,
        &chart.label,
        verbosity,
        include_clock_face,
    ))
}

pub fn narrate_case_chart(
    case_id: &str,
    chart_id: Option<&str>,
    verbosity: NarrationVerbosity,
    include_clock_face: bool,
) -> Result<ChartScreenReaderNarration, String> {
    let cases_dir = crate::cases::resolve_vault_cases_dir();
    narrate_case_chart_in_dir(&cases_dir, case_id, chart_id, verbosity, include_clock_face)
}

#[cfg(test)]
mod tests {

    #[test]
    fn display_reading_prefs_round_trip_and_reject_bad_values() {
        let old: AccessibilityPreferences =
            serde_json::from_str(r#"{"largeTextScale":1.2}"#).unwrap();
        assert_eq!(old.high_visibility, "system");
        assert_eq!(old.reading_font, "default");
        assert_eq!(old.display_scale, 1.0);

        let bad: AccessibilityPreferences = serde_json::from_str(
            r#"{"highVisibility":"max","readingFont":"comic","displayScale":9}"#,
        )
        .unwrap();
        let bad = bad.sanitized();
        assert_eq!(bad.high_visibility, "system");
        assert_eq!(bad.reading_font, "default");
        assert_eq!(bad.display_scale, 1.6);

        let good: AccessibilityPreferences = serde_json::from_str(
            r#"{"highVisibility":"on","readingFont":"intel_one_mono","displayScale":1.3}"#,
        )
        .unwrap();
        let back: AccessibilityPreferences =
            serde_json::from_str(&serde_json::to_string(&good.clone().sanitized()).unwrap()).unwrap();
        assert_eq!(back, good);
    }

    use super::*;

    #[test]
    fn clock_face_mapping_matches_ascendant_nine_oclock_and_mc_top() {
        let asc = 120.0; // 0 deg Leo
        assert_eq!(lon_to_wheel_clock_hour(120.0, asc), 9); // Ascendant = 9 o'clock
        assert_eq!(lon_to_wheel_clock_hour(30.0, asc), 12); // Top / MC area = 12 o'clock
        assert_eq!(lon_to_wheel_clock_hour(300.0, asc), 3); // Descendant = 3 o'clock
        assert_eq!(lon_to_wheel_clock_hour(210.0, asc), 6); // Bottom / IC area = 6 o'clock
    }

    #[test]
    fn chart_narration_eliminates_raw_glyphs_and_covers_all_sections() {
        let narration = narrate_chart_at(
            2451545.0,
            51.4779,
            -0.0015,
            "W",
            Some("J2000 Millennium Sky"),
            NarrationVerbosity::Detailed,
            true,
            None,
            None,
        )
        .expect("chart narration should succeed");

        assert!(narration.has_houses);
        assert_eq!(narration.wheel_clock_walkthrough.len(), 12);
        assert_eq!(narration.wheel_clock_walkthrough[0].clock_hour, 12);
        assert_eq!(narration.planet_narrations.len(), DEFAULT_BODY_IDS.len());
        assert_eq!(narration.house_narrations.len(), 12);
        assert!(!narration.aspect_narrations.is_empty());

        // Never leave unpronounced glyph punctuation inside the spoken transcript
        for forbidden in ["☉", "☽", "♄", "△", "□", "☍", "℞", "°"] {
            assert!(
                !narration.full_spoken_script.contains(forbidden),
                "spoken script should not contain raw glyph {forbidden}"
            );
        }
        assert!(narration.full_spoken_script.contains("Sun at"));
        assert!(narration.full_spoken_script.contains("o'clock on the wheel"));
    }

    #[test]
    fn sign_dms_carry_advances_sign_boundary() {
        assert_eq!(sign_dms_from_lon(29.9999), ("Taurus", 0, 0, 0));
        assert_eq!(sign_dms_from_lon(359.9999), ("Aries", 0, 0, 0));
    }
}
