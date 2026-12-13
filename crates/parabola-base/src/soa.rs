use crate::zodiac::ZodiacPosition;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BodyState {
    pub name: String,
    pub lon: f64,
    pub lat: f64,
    pub dist: f64,
    pub speed: f64,
    pub ra: f64,
    pub dec: f64,
    pub position: ZodiacPosition,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChartSoA {
    pub jd_ut: f64,
    pub planets: Vec<BodyState>,
    pub lots: Vec<BodyState>,
    #[serde(default)]
    pub midpoints: Vec<BodyState>,
    pub houses: Option<Vec<f64>>,
    pub angles: Option<Vec<f64>>, // Asc, MC, etc.
}
