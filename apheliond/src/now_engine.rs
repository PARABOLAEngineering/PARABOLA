use std::collections::HashMap;
use std::sync::{Arc, RwLock};
use serde::{Serialize, Deserialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PlanetNow {
    pub lon: f64,
    pub sign: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NowSnapshot {
    pub timestamp: i64,
    pub jd_ut: f64,
    pub summary: String,
    pub planets: HashMap<String, PlanetNow>,
}

impl Default for NowSnapshot {
    fn default() -> Self {
        Self {
            timestamp: 0,
            jd_ut: 0.0,
            summary: "Initializing...".to_string(),
            planets: HashMap::new(),
        }
    }
}

/// Caches the current sky (real positions from Laminar One, not a
/// placeholder), refreshed on [`Scheduler`](crate::scheduler::Scheduler)'s
/// interval so `Command::GetCurrentSky` never blocks on ephemeris work.
pub struct NowEngine {
    pub current_sky: Arc<RwLock<NowSnapshot>>,
}

impl NowEngine {
    pub fn new() -> Self {
        Self {
            current_sky: Arc::new(RwLock::new(NowSnapshot::default())),
        }
    }

    pub async fn update(&self) {
        let jd_ut = parabola::ops::utc_now_jd();
        let longitudes = parabola::ops::compute_planet_longitudes(jd_ut, parabola::bodies::DEFAULT_BODY_IDS);
        let (_, phase_name) = parabola::analysis::moon_phase_info(jd_ut);

        let mut planets = HashMap::new();
        for (name, lon) in &longitudes {
            let sign = parabola::zodiac::Sign::from_index((lon / 30.0) as usize);
            planets.insert((*name).to_string(), PlanetNow { lon: *lon, sign: format!("{sign:?}") });
        }

        let summary = match (planets.get("Sun"), planets.get("Moon")) {
            (Some(sun), Some(moon)) => {
                let sun_deg = (sun.lon % 30.0).floor() as i32;
                let moon_deg = (moon.lon % 30.0).floor() as i32;
                format!("Sun {sun_deg}° {} • Moon {moon_deg}° {} ({phase_name})", sun.sign, moon.sign)
            }
            _ => "Could not compute current sky (core returned no data)".to_string(),
        };

        let mut sky = self.current_sky.write().unwrap_or_else(|e| e.into_inner());
        sky.timestamp = chrono::Utc::now().timestamp();
        sky.jd_ut = jd_ut;
        sky.summary = summary;
        sky.planets = planets;
    }
}
