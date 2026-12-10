//! Techniques found in Solar Fire / AstroGold-class software that the core lacked:
//! Valens' decennials, the Persian lord of the orb, and Gauquelin sectors.

use serde::{Deserialize, Serialize};

use crate::chart_calc::FullChartAnalysis;
use crate::tropical::planetary_hours::{compute_planetary_hours, planetary_hour_at};

const TROPICAL_YEAR: f64 = 365.242_198_78;
const MONTH_DAYS: f64 = TROPICAL_YEAR / 12.0;

/// Planetary minor years (Valens, Anthology IV); they sum to 129 months.
const MINOR_YEARS: [(&str, u32); 7] = [
    ("Saturn", 30),
    ("Jupiter", 12),
    ("Mars", 15),
    ("Sun", 19),
    ("Venus", 8),
    ("Mercury", 20),
    ("Moon", 25),
];
const DECENNIAL_MONTHS: f64 = 129.0;

/// Chaldean order, slowest first.
const CHALDEAN: [&str; 7] = ["Saturn", "Jupiter", "Mars", "Sun", "Venus", "Mercury", "Moon"];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DecennialSub {
    pub lord: String,
    pub start_jd_ut: f64,
    pub end_jd_ut: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DecennialPeriod {
    pub lord: String,
    pub start_jd_ut: f64,
    pub end_jd_ut: f64,
    pub is_current: bool,
    pub subs: Vec<DecennialSub>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LordOfOrbYear {
    pub age: u32,
    pub lord: String,
    pub is_current: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GauquelinPosition {
    pub body: String,
    /// 1..=36, counted from rising (1) through culmination (10), setting (19) and anti-culmination (28).
    pub sector: u8,
    /// Sectors 36, 1–3 and 9–12: just after rising and upper culmination.
    pub plus_zone: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExtraTechniquesReport {
    /// Starts with the sect light, then the planets following it in zodiacal order.
    pub decennials: Vec<DecennialPeriod>,
    pub lord_of_orb_birth_hour: Option<String>,
    pub lord_of_orb: Vec<LordOfOrbYear>,
    /// Empty for circumpolar bodies or when the chart has no location.
    pub gauquelin: Vec<GauquelinPosition>,
}

fn minor_months(lord: &str) -> f64 {
    MINOR_YEARS.iter().find(|(n, _)| *n == lord).map(|(_, y)| *y as f64).unwrap_or(0.0)
}

/// Seven-planet order for decennials: sect light first, then zodiacal order from it.
pub fn decennial_order(sect_light: &str, lons: &[(&str, f64)]) -> Vec<String> {
    let start = lons.iter().find(|(n, _)| *n == sect_light).map(|(_, l)| *l).unwrap_or(0.0);
    let mut v: Vec<(String, f64)> =
        lons.iter().map(|(n, l)| (n.to_string(), (l - start).rem_euclid(360.0))).collect();
    v.sort_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));
    v.into_iter().map(|(n, _)| n).collect()
}

pub fn compute_decennials(birth_jd_ut: f64, order: &[String], target_jd_ut: f64, years: f64) -> Vec<DecennialPeriod> {
    let major_len = DECENNIAL_MONTHS * MONTH_DAYS;
    let end_all = birth_jd_ut + years * TROPICAL_YEAR;
    let mut out = Vec::new();
    let mut t = birth_jd_ut;
    let mut i = 0usize;
    while t < end_all && !order.is_empty() {
        let lord = &order[i % order.len()];
        let start_idx = order.iter().position(|n| n == lord).unwrap_or(0);
        let mut s = t;
        let subs = (0..order.len())
            .map(|k| {
                let sub_lord = &order[(start_idx + k) % order.len()];
                let len = minor_months(sub_lord) * MONTH_DAYS;
                let sub = DecennialSub { lord: sub_lord.clone(), start_jd_ut: s, end_jd_ut: s + len };
                s += len;
                sub
            })
            .collect();
        out.push(DecennialPeriod {
            lord: lord.clone(),
            start_jd_ut: t,
            end_jd_ut: t + major_len,
            is_current: target_jd_ut >= t && target_jd_ut < t + major_len,
            subs,
        });
        t += major_len;
        i += 1;
    }
    out
}

/// Lord of the orb: the planetary-hour lord at birth rules the first year, then each year
/// passes to the next planet in Chaldean order.
pub fn lord_of_orb_years(hour_lord: &str, target_age: f64, years: u32) -> Vec<LordOfOrbYear> {
    let start = CHALDEAN.iter().position(|p| *p == hour_lord).unwrap_or(0);
    (0..years)
        .map(|age| LordOfOrbYear {
            age,
            lord: CHALDEAN[(start + age as usize) % 7].to_string(),
            is_current: target_age >= age as f64 && target_age < (age + 1) as f64,
        })
        .collect()
}

/// Gauquelin sector (1..=36) from hour angle and declination, or `None` when circumpolar.
pub fn gauquelin_sector(hour_angle_deg: f64, dec_deg: f64, lat_deg: f64) -> Option<u8> {
    let x = -lat_deg.to_radians().tan() * dec_deg.to_radians().tan();
    if !(-1.0..=1.0).contains(&x) {
        return None;
    }
    let dsa = x.acos().to_degrees(); // diurnal semi-arc
    let nsa = 180.0 - dsa;
    // Hour angle runs -DSA (rising) .. 0 (MC) .. +DSA (setting) .. 180 (IC) .. 360-DSA (rising).
    let h = (hour_angle_deg + 180.0).rem_euclid(360.0) - 180.0;
    let frac = if h.abs() <= dsa {
        (h + dsa) / (2.0 * dsa) * 0.5
    } else {
        let below = (h - dsa).rem_euclid(360.0);
        0.5 + below / (2.0 * nsa) * 0.5
    };
    Some(((frac * 36.0).floor() as u8).min(35) + 1)
}

pub fn compute_extra_techniques(analysis: &FullChartAnalysis, target_jd_ut: f64) -> ExtraTechniquesReport {
    let lons: Vec<(&str, f64)> = CHALDEAN
        .iter()
        .filter_map(|n| analysis.planets.iter().find(|p| p.name == *n).map(|p| (*n, p.lon)))
        .collect();
    let sect_light = if analysis.is_day_chart { "Sun" } else { "Moon" };
    let order = decennial_order(sect_light, &lons);
    let decennials = compute_decennials(analysis.jd_ut, &order, target_jd_ut, 100.0);

    let hour_lord = compute_planetary_hours(analysis.jd_ut, analysis.lat, analysis.lon)
        .ok()
        .and_then(|rep| planetary_hour_at(&rep, analysis.jd_ut).map(|h| h.ruler.clone()));
    let age = (target_jd_ut - analysis.jd_ut) / TROPICAL_YEAR;
    let lord_of_orb = hour_lord.as_deref().map(|l| lord_of_orb_years(l, age, 100)).unwrap_or_default();

    let gauquelin = analysis
        .planets
        .iter()
        .filter(|p| p.ra.is_finite() && p.dec.is_finite())
        .filter_map(|p| {
            gauquelin_sector(analysis.armc - p.ra, p.dec, analysis.lat).map(|sector| GauquelinPosition {
                body: p.name.clone(),
                sector,
                plus_zone: matches!(sector, 36 | 1..=3 | 9..=12),
            })
        })
        .collect();

    ExtraTechniquesReport { decennials, lord_of_orb_birth_hour: hour_lord, lord_of_orb, gauquelin }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn minor_years_fill_one_decennial() {
        assert_eq!(MINOR_YEARS.iter().map(|(_, y)| y).sum::<u32>(), 129);
        let order: Vec<String> = CHALDEAN.iter().map(|s| s.to_string()).collect();
        let d = compute_decennials(0.0, &order, 10.0, 30.0);
        assert_eq!(d[0].lord, "Saturn");
        assert!(d[0].is_current);
        assert_eq!(d[0].subs[0].lord, "Saturn", "sub-periods start with the major lord");
        assert!((d[0].subs.last().unwrap().end_jd_ut - d[0].end_jd_ut).abs() < 1e-6);
        assert_eq!(d[1].subs[0].lord, "Jupiter");
    }

    #[test]
    fn decennial_order_follows_the_zodiac_from_the_sect_light() {
        let lons = [("Sun", 100.0), ("Moon", 10.0), ("Mars", 120.0), ("Venus", 90.0)];
        assert_eq!(decennial_order("Sun", &lons), ["Sun", "Mars", "Moon", "Venus"]);
    }

    #[test]
    fn lord_of_orb_advances_in_chaldean_order() {
        let y = lord_of_orb_years("Mars", 2.5, 4);
        let lords: Vec<_> = y.iter().map(|l| l.lord.as_str()).collect();
        assert_eq!(lords, ["Mars", "Sun", "Venus", "Mercury"]);
        assert!(y[2].is_current);
    }

    #[test]
    fn gauquelin_sectors_hit_the_four_angles() {
        // Equator, dec 0: semi-arcs are 90°. Rising H=-90 -> 1, MC H=0 -> 10, setting -> 19, IC -> 28.
        assert_eq!(gauquelin_sector(-89.9, 0.0, 0.0), Some(1));
        assert_eq!(gauquelin_sector(0.1, 0.0, 0.0), Some(10));
        assert_eq!(gauquelin_sector(90.1, 0.0, 0.0), Some(19));
        assert_eq!(gauquelin_sector(180.1, 0.0, 0.0), Some(28));
        assert_eq!(gauquelin_sector(0.0, 80.0, 60.0), None, "circumpolar");
    }
}

#[cfg(test)]
mod ayanamsa_extension_tests {
    use laminar_one::bindings::{PB_SIDM_DULAKARA, PB_SIDM_ROHINI_PAKSHA, SEFLG_SWIEPH};
    use laminar_one::{swe_get_ayanamsa_ex_ut, swe_set_sid_mode};

    fn aya(mode: u32) -> f64 {
        let mut d = 0.0;
        unsafe {
            swe_set_sid_mode(mode as i32, 0.0, 0.0);
            swe_get_ayanamsa_ex_ut(2_451_545.0, SEFLG_SWIEPH as i32, &mut d, std::ptr::null_mut());
        }
        d
    }

    #[test]
    fn extension_ayanamsas_have_their_published_values_at_j2000() {
        let rohini = aya(PB_SIDM_ROHINI_PAKSHA);
        assert!((rohini - 23.12).abs() < 0.05, "Aldebaran 69.79° - 46.67° ≈ 23.12°, got {rohini}");
        // Zero 53 years before Lahiri VP285 (zero 285 CE): ~53 × 50" ≈ 0.74° more.
        let dulakara = aya(PB_SIDM_DULAKARA);
        let vp285 = aya(laminar_one::bindings::SE_SIDM_LAHIRI_VP285);
        assert!((dulakara - vp285 - 0.74).abs() < 0.03, "got {dulakara} vs VP285 {vp285}");
    }
}
