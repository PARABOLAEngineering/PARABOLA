//! Mundane astrology: Aries ingress (the Sun's entry into 0° Aries) and the
//! Jupiter–Saturn grand conjunction cycle, including the trigon shift.

use chrono::Datelike;
use laminar_one::bindings::{SE_JUPITER, SE_SATURN, SE_SUN};
use laminar_one::geom::signed_angle_diff_deg;
use serde::{Deserialize, Serialize};

use crate::analysis::compute_planet_kinematics_with_sidereal;
use crate::chart_model::jd_to_utc;
use crate::dasha::jd_to_iso_utc;
use crate::zodiac::sign_name;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AriesIngress {
    pub jd_ut: f64,
    pub utc: String,
    pub year: i32,
    pub sun_lon_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GrandConjunction {
    pub jd_ut: f64,
    pub utc: String,
    pub sign_index: u8,
    pub sign_name: String,
    pub jupiter_lon_deg: f64,
    pub saturn_lon_deg: f64,
    /// True when the conjunction changes triplicity relative to the previous one.
    pub trigon_shift: bool,
    /// 1-based index in the series (the first returned conjunction is 1).
    pub cycle_number: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MundaneReport {
    pub ingresses: Vec<AriesIngress>,
    pub grand_conjunctions: Vec<GrandConjunction>,
    pub notes: Vec<String>,
}

fn body_lon(jd: f64, id: u32) -> Result<f64, String> {
    compute_planet_kinematics_with_sidereal(jd, &[id as i32], None, None)?
        .first()
        .map(|r| r.2)
        .filter(|l| l.is_finite())
        .ok_or_else(|| format!("Body {id} unavailable at JD {jd:.5}"))
}

fn body_lon_opt(jd: f64, id: u32) -> Option<f64> {
    body_lon(jd, id).ok()
}

/// Bisection root finder on a function that may be undefined at some samples.
fn refine<F>(mut lo: f64, mut hi: f64, f: F) -> Option<f64>
where
    F: Fn(f64) -> Option<f64>,
{
    let mut flo = f(lo)?;
    let fhi = f(hi)?;
    if flo == 0.0 {
        return Some(lo);
    }
    if fhi == 0.0 {
        return Some(hi);
    }
    if flo.signum() == fhi.signum() {
        return None;
    }
    for _ in 0..64 {
        let mid = 0.5 * (lo + hi);
        let fm = f(mid)?;
        if fm == 0.0 || (hi - lo).abs() < 1e-8 {
            return Some(mid);
        }
        if flo.signum() != fm.signum() {
            hi = mid;
        } else {
            lo = mid;
            flo = fm;
        }
    }
    Some(0.5 * (lo + hi))
}

fn validate_range(start_jd_ut: f64, end_jd_ut: f64) -> Result<(), String> {
    if !start_jd_ut.is_finite() || !end_jd_ut.is_finite() {
        return Err("Julian Dates must be finite".to_string());
    }
    if end_jd_ut <= start_jd_ut {
        return Err("End Julian Date must be after the start".to_string());
    }
    Ok(())
}

pub fn compute_aries_ingresses(
    start_jd_ut: f64,
    end_jd_ut: f64,
) -> Result<Vec<AriesIngress>, String> {
    validate_range(start_jd_ut, end_jd_ut)?;

    let offset = |jd: f64| body_lon_opt(jd, SE_SUN).map(|l| signed_angle_diff_deg(0.0, l));

    let step = 2.0;
    let mut t = start_jd_ut;
    let mut prev =
        offset(t).ok_or_else(|| "Sun unavailable at the start of the range".to_string())?;
    let mut out: Vec<AriesIngress> = Vec::new();

    while t < end_jd_ut {
        let next_t = (t + step).min(end_jd_ut);
        let next = offset(next_t).ok_or_else(|| format!("Sun unavailable near JD {next_t:.5}"))?;
        if prev.abs() < 90.0 && next.abs() < 90.0 && prev.signum() != next.signum() {
            if let Some(root) = refine(t, next_t, offset) {
                if out
                    .last()
                    .is_none_or(|last: &AriesIngress| (root - last.jd_ut).abs() > 2.0)
                {
                    let year = jd_to_utc(root).year();
                    out.push(AriesIngress {
                        jd_ut: root,
                        utc: jd_to_iso_utc(root),
                        year,
                        sun_lon_deg: 0.0,
                    });
                }
            }
        }
        prev = next;
        t = next_t;
    }
    Ok(out)
}

fn element_of(sign_index: u8) -> u8 {
    sign_index % 4
}

pub fn compute_grand_conjunctions(
    start_jd_ut: f64,
    end_jd_ut: f64,
) -> Result<Vec<GrandConjunction>, String> {
    validate_range(start_jd_ut, end_jd_ut)?;

    let relative = |jd: f64| -> Option<f64> {
        let ju = body_lon_opt(jd, SE_JUPITER)?;
        let sa = body_lon_opt(jd, SE_SATURN)?;
        Some(signed_angle_diff_deg(ju, sa))
    };

    let step = 3.0;
    let mut t = start_jd_ut;
    let mut prev = relative(t)
        .ok_or_else(|| "Jupiter/Saturn unavailable at the start of the range".to_string())?;
    let mut out: Vec<GrandConjunction> = Vec::new();

    while t < end_jd_ut {
        let next_t = (t + step).min(end_jd_ut);
        let next = relative(next_t)
            .ok_or_else(|| format!("Jupiter/Saturn unavailable near JD {next_t:.5}"))?;
        if prev.abs() < 20.0 && next.abs() < 20.0 && prev.signum() != next.signum() {
            if let Some(root) = refine(t, next_t, relative) {
                let ju = body_lon(root, SE_JUPITER)?;
                let sa = body_lon(root, SE_SATURN)?;
                let sign_index = ((ju.rem_euclid(360.0) / 30.0).floor() as u8) % 12;
                let prev_element = out.last().map(|c| element_of(c.sign_index));
                let trigon_shift = prev_element.is_some_and(|e| e != element_of(sign_index));
                out.push(GrandConjunction {
                    jd_ut: root,
                    utc: jd_to_iso_utc(root),
                    sign_index,
                    sign_name: sign_name(sign_index as usize).to_string(),
                    jupiter_lon_deg: ju,
                    saturn_lon_deg: sa,
                    trigon_shift,
                    cycle_number: out.len() as u32 + 1,
                });
            }
        }
        prev = next;
        t = next_t;
    }
    Ok(out)
}

pub fn compute_mundane_report(start_jd_ut: f64, end_jd_ut: f64) -> Result<MundaneReport, String> {
    let ingresses = compute_aries_ingresses(start_jd_ut, end_jd_ut)?;
    let grand_conjunctions = compute_grand_conjunctions(start_jd_ut, end_jd_ut)?;
    let mut notes = Vec::new();
    notes.push(format!(
        "{} Aries ingress(es) and {} Jupiter–Saturn conjunction(s) in the requested span.",
        ingresses.len(),
        grand_conjunctions.len()
    ));
    if grand_conjunctions.iter().any(|c| c.trigon_shift) {
        notes.push(
            "At least one conjunction changes triplicity: a historical marker of the trigon shift."
                .to_string(),
        );
    }
    Ok(MundaneReport {
        ingresses,
        grand_conjunctions,
        notes,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_the_2000_aries_ingress() {
        let start = 2451544.5; // 2000-01-01
        let end = start + 366.0;
        let ingresses = compute_aries_ingresses(start, end).unwrap();
        assert!(!ingresses.is_empty());
        let first = &ingresses[0];
        assert_eq!(first.year, 2000);
        // The March equinox is around 20 March 2000, JD ≈ 2451624.
        assert!((first.jd_ut - 2451623.5).abs() < 2.0, "got {}", first.jd_ut);
    }

    #[test]
    fn finds_the_2000_grand_conjunction() {
        let start = 2451544.5;
        let end = start + 400.0;
        let conjunctions = compute_grand_conjunctions(start, end).unwrap();
        assert!(!conjunctions.is_empty());
        // The May 2000 Jupiter–Saturn conjunction fell in Taurus, near the
        // Gemini boundary (it was a late-Taurus conjunction).
        let first = &conjunctions[0];
        assert!(
            matches!(first.sign_name.as_str(), "Taurus" | "Gemini"),
            "got {}",
            first.sign_name
        );
        assert_eq!(first.cycle_number, 1);
    }
}
