//! Sudarshana Chakra — the three-frame Vedic overlay.
//!
//! The Sudarshana ("disc of Vishnu") reads the same graha positions through
//! three reference frames: the **Lagna** chart (Lagna as the 1st), the
//! **Chandra** chart (the Moon's sign as the 1st) and the **Surya** chart (the
//! Sun's sign as the 1st). A graha that falls in an auspicious house in all
//! three frames is regarded as consistently strong; one that falls in a
//! dusthana in all three is consistently weak. These are descriptive,
//! multi-frame readings, not predictions.

use serde::{Deserialize, Serialize};

use crate::vedic::Graha;

/// Houses counted as auspicious (1, 2, 4, 5, 7, 9, 10, 11).
const AUSPICIOUS_HOUSES: [u8; 8] = [1, 2, 4, 5, 7, 9, 10, 11];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SudarshanaBody {
    pub name: String,
    /// Sign index (0 = Aries) the body occupies.
    pub sign_index: usize,
    pub sign_name: String,
    pub lagna_house: u8,
    pub chandra_house: u8,
    pub surya_house: u8,
    /// "strong" | "mixed" | "weak".
    pub composite: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SudarshanaReport {
    pub lagna_sign: String,
    pub chandra_sign: String,
    pub surya_sign: String,
    pub bodies: Vec<SudarshanaBody>,
    pub notes: Vec<String>,
}

#[inline]
fn sign_of(lon: f64) -> usize {
    ((lon.rem_euclid(360.0)) / 30.0).floor() as usize % 12
}

fn sign_name(sign: usize) -> &'static str {
    crate::zodiac::sign_name(sign)
}

#[inline]
fn house_from(ref_sign: usize, sign: usize) -> u8 {
    (((sign + 12 - ref_sign) % 12) + 1) as u8
}

fn is_auspicious(house: u8) -> bool {
    AUSPICIOUS_HOUSES.contains(&house)
}

/// Compute the Sudarshana overlay from the seven classical graha longitudes
/// (`lons` in [`Graha::ALL`] order, sidereal) and the sidereal Ascendant
/// longitude. Rahu may optionally be supplied; Ketu is derived 180° opposite.
pub fn compute_sudarshana(
    lons: &[f64; 7],
    asc_sid_lon: f64,
    rahu_lon: Option<f64>,
) -> SudarshanaReport {
    let lagna_sign = sign_of(asc_sid_lon);
    let chandra_sign = sign_of(lons[Graha::Moon.idx()]);
    let surya_sign = sign_of(lons[Graha::Sun.idx()]);

    let mut bodies = Vec::with_capacity(9);
    let grahas: Vec<(String, f64)> = Graha::ALL
        .iter()
        .map(|g| (g.name().to_string(), lons[g.idx()]))
        .chain(rahu_lon.map(|r| ("Rahu".to_string(), r)))
        .chain(rahu_lon.map(|r| ("Ketu".to_string(), r + 180.0)))
        .collect();

    for (name, lon) in grahas {
        let sign = sign_of(lon);
        let lagna_house = house_from(lagna_sign, sign);
        let chandra_house = house_from(chandra_sign, sign);
        let surya_house = house_from(surya_sign, sign);
        let good = [lagna_house, chandra_house, surya_house]
            .iter()
            .filter(|h| is_auspicious(**h))
            .count();
        let composite = match good {
            3 => "strong",
            0 => "weak",
            _ => "mixed",
        };
        bodies.push(SudarshanaBody {
            name,
            sign_index: sign,
            sign_name: sign_name(sign).to_string(),
            lagna_house,
            chandra_house,
            surya_house,
            composite: composite.to_string(),
        });
    }

    let strong: Vec<&str> = bodies
        .iter()
        .filter(|b| b.composite == "strong")
        .map(|b| b.name.as_str())
        .collect();
    let weak: Vec<&str> = bodies
        .iter()
        .filter(|b| b.composite == "weak")
        .map(|b| b.name.as_str())
        .collect();

    let mut notes = vec![
        format!(
            "Reference frames: Lagna in {}, the Moon in {}, the Sun in {}.",
            sign_name(lagna_sign),
            sign_name(chandra_sign),
            sign_name(surya_sign)
        ),
    ];
    notes.push(if strong.is_empty() {
        "No graha is auspicious in all three frames; the reading rests on the mixed placements."
            .to_string()
    } else {
        format!(
            "Consistently strong across all three frames: {}.",
            strong.join(", ")
        )
    });
    if !weak.is_empty() {
        notes.push(format!(
            "Consistently in dusthanas across all three frames: {}.",
            weak.join(", ")
        ));
    }
    notes.push(
        "Sudarshana is a multi-frame reading, not an additional chart or a prediction."
            .to_string(),
    );

    SudarshanaReport {
        lagna_sign: sign_name(lagna_sign).to_string(),
        chandra_sign: sign_name(chandra_sign).to_string(),
        surya_sign: sign_name(surya_sign).to_string(),
        bodies,
        notes,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lons(sun: f64, moon: f64, rest_offset: f64) -> [f64; 7] {
        // Sun, Moon, Mars, Mercury, Jupiter, Venus, Saturn.
        [
            sun,
            moon,
            rest_offset,
            rest_offset + 30.0,
            rest_offset + 60.0,
            rest_offset + 90.0,
            rest_offset + 120.0,
        ]
    }

    #[test]
    fn sudarshana_frames_share_signs_for_conjunctions() {
        // Ascendant in Aries; Sun and Moon also in Aries.
        let report = compute_sudarshana(&lons(10.0, 20.0, 40.0), 5.0, None);
        assert_eq!(report.lagna_sign, "Aries");
        assert_eq!(report.chandra_sign, "Aries");
        assert_eq!(report.surya_sign, "Aries");
        // Aries is the 1st in all three frames, so the Sun is strong everywhere.
        let sun = report
            .bodies
            .iter()
            .find(|b| b.name == "Sun")
            .expect("Sun present");
        assert_eq!((sun.lagna_house, sun.chandra_house, sun.surya_house), (1, 1, 1));
        assert_eq!(sun.composite, "strong");
    }

    #[test]
    fn sudarshana_tracks_three_distinct_references() {
        // Lagna Aries (0°), Moon Cancer (100°), Sun Capricorn (280°).
        let report = compute_sudarshana(&lons(280.0, 100.0, 10.0), 0.0, None);
        assert_eq!(report.lagna_sign, "Aries");
        assert_eq!(report.chandra_sign, "Cancer");
        assert_eq!(report.surya_sign, "Capricorn");
        // Saturn at 130° (Leo): 5th from Aries, 2nd from Cancer, 8th from Capricorn.
        let saturn = report
            .bodies
            .iter()
            .find(|b| b.name == "Saturn")
            .expect("Saturn present");
        assert_eq!(
            (saturn.lagna_house, saturn.chandra_house, saturn.surya_house),
            (5, 2, 8)
        );
    }
}
