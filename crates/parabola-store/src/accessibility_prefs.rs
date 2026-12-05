//! Accessibility preferences stored with the UI preferences.

use serde::{Deserialize, Serialize};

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
    /// Show planet, sign and decan notes when the pointer rests on the wheel.
    #[serde(default = "default_true_pref")]
    pub chart_hover_tooltips: bool,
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
            chart_hover_tooltips: true,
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
