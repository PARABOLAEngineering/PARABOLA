//! Synchronized Wide-Display / Chromecast / AirPlay Stage State & Remote Control Actions.

use std::sync::{Mutex, OnceLock};

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastStageState {
    pub connected: bool,
    pub transport: String,
    pub device_name: String,
    pub frozen: bool,
    pub view_mode: String,
    pub case_id: Option<String>,
    pub chart_id: Option<String>,
    pub secondary_chart_id: Option<String>,
    pub title: String,
    pub subtitle: String,
    pub jd_ut: f64,
    pub natal_jd_ut: f64,
    pub lat: f64,
    pub lon: f64,
    pub has_location: bool,
    pub hsys: String,
    pub sidereal_ayanamsa: Option<i32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sidereal_config: Option<laminar_one::sidereal::SiderealConfig>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reproducibility_fingerprint: Option<String>,
    pub selected_planet_index: Option<usize>,
    pub show_aspects: bool,
    pub show_lots: bool,
    pub zr_lot_index: u8,
    pub ephemeris_year: i32,
    pub globe_lat: f64,
    pub globe_lon: f64,
    pub globe_zoom: f64,
    pub acg_2d_mode: bool,
    pub sky_azimuth_deg: f64,
    pub sky_altitude_deg: f64,
    pub sky_fov_scale: f64,
    pub orrery_yaw_deg: f64,
    pub orrery_pitch_deg: f64,
    pub orrery_zoom: f64,
    pub revision: u64,
}

impl Default for CastStageState {
    fn default() -> Self {
        let now_jd = crate::ops::utc_now_jd();
        Self {
            connected: false,
            transport: "none".to_string(),
            device_name: String::new(),
            frozen: false,
            view_mode: "chart".to_string(),
            case_id: None,
            chart_id: None,
            secondary_chart_id: None,
            title: "LIVE SKY (UTC)".to_string(),
            subtitle: "Greenwich Observatory".to_string(),
            jd_ut: now_jd,
            natal_jd_ut: now_jd,
            lat: 51.4779,
            lon: -0.0015,
            has_location: true,
            hsys: "W".to_string(),
            sidereal_ayanamsa: None,
            sidereal_config: None,
            reproducibility_fingerprint: None,
            selected_planet_index: None,
            show_aspects: true,
            show_lots: true,
            zr_lot_index: 0,
            ephemeris_year: 2026,
            globe_lat: 20.0,
            globe_lon: 0.0,
            globe_zoom: 1.0,
            acg_2d_mode: false,
            sky_azimuth_deg: 180.0,
            sky_altitude_deg: 35.0,
            sky_fov_scale: 1.0,
            orrery_yaw_deg: 35.0,
            orrery_pitch_deg: 28.0,
            orrery_zoom: 1.0,
            revision: 0,
        }
    }
}

static STAGE_STATE: OnceLock<Mutex<CastStageState>> = OnceLock::new();

fn state_lock() -> &'static Mutex<CastStageState> {
    STAGE_STATE.get_or_init(|| Mutex::new(CastStageState::default()))
}

fn snake_to_camel(key: &str) -> String {
    if !key.contains('_') {
        return key.to_string();
    }
    let mut out = String::with_capacity(key.len());
    let mut upper_next = false;
    for ch in key.chars() {
        if ch == '_' {
            upper_next = true;
        } else if upper_next {
            out.extend(ch.to_uppercase());
            upper_next = false;
        } else {
            out.push(ch);
        }
    }
    out
}

pub fn get_cast_stage_state() -> CastStageState {
    state_lock()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clone()
}

pub fn update_cast_stage_state(patch: &Value) -> Result<CastStageState, String> {
    let patch_obj = patch
        .as_object()
        .ok_or_else(|| "UpdateCastStageState requires a JSON object patch".to_string())?;
    let mut guard = state_lock().lock().unwrap_or_else(|e| e.into_inner());
    let mut base_val =
        serde_json::to_value(&*guard).map_err(|e| format!("Serialize stage state failed: {e}"))?;
    let base_map: &mut Map<String, Value> = base_val
        .as_object_mut()
        .ok_or_else(|| "Internal stage state serialization error".to_string())?;

    for (raw_k, v) in patch_obj {
        let k = snake_to_camel(raw_k);
        if k != "revision" {
            base_map.insert(k, v.clone());
        }
    }

    let mut next: CastStageState = serde_json::from_value(base_val)
        .map_err(|e| format!("Invalid CastStageState patch field: {e}"))?;
    next.revision = guard.revision.saturating_add(1);
    *guard = next.clone();
    Ok(next)
}

pub fn apply_cast_remote_action(
    action: &str,
    delta_days: Option<f64>,
    delta_x: Option<f64>,
    delta_y: Option<f64>,
    zoom_factor: Option<f64>,
    view_mode: Option<&str>,
    planet_index: Option<usize>,
) -> Result<CastStageState, String> {
    let mut guard = state_lock().lock().unwrap_or_else(|e| e.into_inner());
    match action.trim() {
        "step_time" => {
            let delta = delta_days.unwrap_or(1.0);
            if !delta.is_finite() {
                return Err("delta_days must be finite".to_string());
            }
            guard.jd_ut += delta;
        }
        "jump_now" => {
            guard.jd_ut = crate::ops::utc_now_jd();
        }
        "jump_natal" => {
            guard.jd_ut = guard.natal_jd_ut;
        }
        "pan_viewport" => {
            let dx = delta_x.unwrap_or(0.0);
            let dy = delta_y.unwrap_or(0.0);
            match guard.view_mode.as_str() {
                "acg_globe" => {
                    guard.globe_lon = (guard.globe_lon + dx).rem_euclid(360.0);
                    if guard.globe_lon > 180.0 {
                        guard.globe_lon -= 360.0;
                    }
                    guard.globe_lat = (guard.globe_lat + dy).clamp(-85.0, 85.0);
                }
                "planetarium_sky" => {
                    guard.sky_azimuth_deg = (guard.sky_azimuth_deg + dx).rem_euclid(360.0);
                    guard.sky_altitude_deg = (guard.sky_altitude_deg + dy).clamp(-89.0, 89.0);
                }
                "planetarium_solar" => {
                    guard.orrery_yaw_deg = (guard.orrery_yaw_deg + dx).rem_euclid(360.0);
                    guard.orrery_pitch_deg = (guard.orrery_pitch_deg + dy).clamp(-85.0, 85.0);
                }
                _ => {
                    guard.globe_lon = (guard.globe_lon + dx).rem_euclid(360.0);
                    if guard.globe_lon > 180.0 {
                        guard.globe_lon -= 360.0;
                    }
                    guard.globe_lat = (guard.globe_lat + dy).clamp(-85.0, 85.0);
                }
            }
        }
        "zoom_viewport" => {
            let factor = zoom_factor.unwrap_or(1.0).clamp(0.25, 4.0);
            match guard.view_mode.as_str() {
                "acg_globe" => guard.globe_zoom = (guard.globe_zoom * factor).clamp(0.4, 5.0),
                "planetarium_sky" => {
                    guard.sky_fov_scale = (guard.sky_fov_scale * factor).clamp(0.4, 5.0);
                }
                "planetarium_solar" => {
                    guard.orrery_zoom = (guard.orrery_zoom * factor).clamp(0.4, 5.0);
                }
                _ => guard.globe_zoom = (guard.globe_zoom * factor).clamp(0.4, 5.0),
            }
        }
        "set_mode" => {
            if let Some(m) = view_mode.map(str::trim).filter(|s| !s.is_empty()) {
                guard.view_mode = m.to_string();
            }
        }
        "select_planet" => {
            guard.selected_planet_index = planet_index;
        }
        "toggle_aspects" => {
            guard.show_aspects = !guard.show_aspects;
        }
        "toggle_lots" => {
            guard.show_lots = !guard.show_lots;
        }
        "toggle_freeze" => {
            guard.frozen = !guard.frozen;
        }
        "disconnect" => {
            guard.connected = false;
            guard.frozen = false;
            guard.transport = "none".to_string();
            guard.device_name.clear();
        }
        other => {
            return Err(format!("Unknown cast remote action '{other}'"));
        }
    }
    guard.revision = guard.revision.saturating_add(1);
    Ok(guard.clone())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn cast_stage_state_updates_and_applies_remote_actions() {
        let initial = update_cast_stage_state(&json!({
            "connected": true,
            "transport": "chromecast",
            "deviceName": "Living Room TV",
            "view_mode": "acg_globe",
            "jdUt": 2451545.0,
            "natal_jd_ut": 2451545.0,
            "globe_lat": 10.0,
            "globe_lon": 170.0,
            "globe_zoom": 1.0,
        }))
        .unwrap();
        assert!(initial.connected);
        assert_eq!(initial.transport, "chromecast");
        assert_eq!(initial.device_name, "Living Room TV");

        let panned = apply_cast_remote_action(
            "pan_viewport",
            None,
            Some(25.0),
            Some(95.0),
            None,
            None,
            None,
        )
        .unwrap();
        assert!((panned.globe_lon - (-165.0)).abs() < 1e-6);
        assert!((panned.globe_lat - 85.0).abs() < 1e-6);

        let stepped =
            apply_cast_remote_action("step_time", Some(7.0), None, None, None, None, None).unwrap();
        assert!((stepped.jd_ut - 2451552.0).abs() < 1e-6);

        let jumped =
            apply_cast_remote_action("jump_natal", None, None, None, None, None, None).unwrap();
        assert!((jumped.jd_ut - 2451545.0).abs() < 1e-6);

        let switched = apply_cast_remote_action(
            "set_mode",
            None,
            None,
            None,
            None,
            Some("planetarium_sky"),
            None,
        )
        .unwrap();
        assert_eq!(switched.view_mode, "planetarium_sky");

        let disconnected =
            apply_cast_remote_action("disconnect", None, None, None, None, None, None).unwrap();
        assert!(!disconnected.connected);
        assert_eq!(disconnected.transport, "none");
    }
}
