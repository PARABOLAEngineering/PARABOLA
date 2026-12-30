//! Synastry: the astrology of relationships — the pieces that sit on top of
//! the existing comparison machinery.
//!
//! The heavy lifting already lives elsewhere and is reused by the suite:
//!
//! - degree-based cross aspects and house overlays: [`crate::sparse::compute_chart_comparison`]
//! - composite and Davison charts: [`crate::tropical::charts::compute_composite_chart`]
//!   and [`crate::tropical::charts::compute_davison_chart`]
//! - the scored verdict: [`crate::connections`] (main crate)
//! - Vedic guna milan: [`crate::vedic::nakshatra_adv::compute_ashtakoota`]
//!
//! This module adds what was missing, all grounded in the astro-kb corpus:
//!
//! - **sign-based bonds** — "aspects between two charts are found by counting
//!   signs apart": the relationship begins when the signs configure and grows
//!   more intense as the degree aspect turns exact;
//! - **the classic luminary cross-checks** — Moon on Sun, Sun on Ascendant,
//!   Venus with Mars, and friends;
//! - **contact weight** — the tradition's valence for each cross contact
//!   (Venus–Mars conjunction flows, Saturn presses, squares and oppositions
//!   challenge), used to rank and score the overlay;
//! - **composite enrichment** — the aspects inside the composite chart and
//!   its elemental balance, since the composite is read like a natal chart.

use serde::{Deserialize, Serialize};

use crate::chart_calc::{signed_lon_diff, ASPECT_STD};

// ─────────────────────────────────────────────────────────────────────────────
// Input: the parts of a chart synastry reads
// ─────────────────────────────────────────────────────────────────────────────

/// One partner's chart, reduced to what synastry reads: labelled bodies by
/// longitude and the Ascendant. Built from a sparse comparison chart or a
/// full chart analysis.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairChart {
    pub label: String,
    pub bodies: Vec<PairBody>,
    /// Ascendant longitude, when the birth time is known.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub asc: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairBody {
    pub id: i32,
    pub name: String,
    pub lon: f64,
}

impl PairChart {
    /// From a sparse comparison chart (uncertainty-aware, works with
    /// year-only births).
    pub fn from_sparse(
        analysis: &crate::sparse::SparseChartAnalysis,
        label: &str,
    ) -> PairChart {
        PairChart {
            label: label.to_string(),
            bodies: analysis
                .planets
                .iter()
                .map(|p| PairBody {
                    id: p.id,
                    name: p.name.clone(),
                    lon: p.lon,
                })
                .collect(),
            asc: analysis.asc,
        }
    }

    /// From a full chart analysis, adding the Ascendant as a readable point.
    pub fn from_analysis(
        analysis: &crate::chart_calc::FullChartAnalysis,
        label: &str,
    ) -> PairChart {
        let mut bodies: Vec<PairBody> = analysis
            .planets
            .iter()
            .map(|p| PairBody {
                id: p.id,
                name: p.name.clone(),
                lon: p.lon,
            })
            .collect();
        if analysis.asc_ok() {
            bodies.push(PairBody {
                id: crate::chart_model::ASC_ID,
                name: "Ascendant".to_string(),
                lon: analysis.asc,
            });
        }
        PairChart {
            label: label.to_string(),
            bodies,
            asc: analysis.asc_ok().then(|| analysis.asc),
        }
    }

    fn body(&self, name: &str) -> Option<f64> {
        self.bodies.iter().find(|b| b.name == name).map(|b| b.lon)
    }

    fn sign_index_of(&self, lon: f64) -> usize {
        (lon.rem_euclid(360.0) / 30.0).floor() as usize % 12
    }
}

use crate::chart_calc::FullChartAnalysis;

impl FullChartAnalysis {
    /// True when the chart carries usable angles (a known birth time).
    pub fn asc_ok(&self) -> bool {
        self.asc.is_finite() && self.cusps.len() >= 13
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Contact weight: the tradition's valence for a cross contact
// ─────────────────────────────────────────────────────────────────────────────

/// How much a body carries in a relationship reading.
fn importance(name: &str) -> f64 {
    match name {
        "Sun" | "Moon" | "Venus" => 3.0,
        "Mars" => 2.5,
        "Ascendant" => 2.5,
        "Mercury" | "Jupiter" | "Saturn" => 1.5,
        "Uranus" | "Neptune" | "Pluto" => 0.8,
        _ => 0.6,
    }
}

fn is_hard_body(name: &str) -> bool {
    matches!(name, "Mars" | "Saturn" | "Uranus" | "Neptune" | "Pluto")
}

/// The valence of a cross aspect: how the literature reads this contact.
/// +1 flows, -1 presses. Venus–Mars conjunctions are pure flow; Saturn
/// conjunctions bind rather than blend; oppositions attract as much as they
/// strain.
pub fn contact_valence(body_a: &str, body_b: &str, aspect: &str) -> f64 {
    let lovers = matches!((body_a, body_b), ("Venus", "Mars") | ("Mars", "Venus"));
    match aspect {
        "Trine" => 1.0,
        "Sextile" => 0.8,
        "Conjunction" if lovers => 1.0,
        "Conjunction" if body_a == "Saturn" || body_b == "Saturn" => 0.3,
        "Conjunction" if is_hard_body(body_a) || is_hard_body(body_b) => -0.2,
        "Conjunction" => 0.9,
        "Opposition" if lovers => 0.4,
        "Opposition" => -0.3,
        "Square" => -0.7,
        "Quincunx" => -0.3,
        "Semisextile" => -0.3,
        _ => 0.0,
    }
}

/// The weight of one cross contact: valence × body importance × orb
/// tightness. Positive weights are strengths, negative weights challenges.
pub fn contact_weight(body_a: &str, body_b: &str, aspect: &str, orb_deg: f64, max_orb: f64) -> f64 {
    let valence = contact_valence(body_a, body_b, aspect);
    let tightness = (1.0 - 0.6 * orb_deg / max_orb).clamp(0.2, 1.0);
    valence * importance(body_a) * importance(body_b) / 9.0 * tightness
}

/// The flat orb of an aspect by name, for callers weighting contacts.
pub fn aspect_max_orb(aspect: &str) -> f64 {
    ASPECT_STD
        .iter()
        .find(|&&(n, _, _)| n == aspect)
        .map(|&(_, _, o)| o)
        .unwrap_or(3.0)
}

// ─────────────────────────────────────────────────────────────────────────────
// Sign-based bonds (counting signs apart)
// ─────────────────────────────────────────────────────────────────────────────

/// A bond found by counting signs apart: the configuration between two
/// planets' signs, independent of degrees.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SignBond {
    pub body: String,
    /// Signs from A's body to B's body, counted the short way, 0..=6.
    pub signs_apart: usize,
    /// Sign-based aspect name for that distance.
    pub kind: String,
    /// -1 .. +1.
    pub harmony: f64,
}

/// The bodies the counting-signs method reads: the lights and personal planets.
const SIGN_BOND_BODIES: [&str; 5] = ["Sun", "Moon", "Mercury", "Venus", "Mars"];

/// Sign-based bonds between the two charts' personal planets. The tradition
/// holds that the relationship begins when the signs configure and grows more
/// intense as the degree-based aspect turns exact.
pub fn sign_bonds(a: &PairChart, b: &PairChart) -> Vec<SignBond> {
    let mut out = Vec::new();
    for name in SIGN_BOND_BODIES {
        let (Some(lon_a), Some(lon_b)) = (a.body(name), b.body(name)) else {
            continue;
        };
        let sa = a.sign_index_of(lon_a);
        let sb = b.sign_index_of(lon_b);
        let apart = sa.abs_diff(sb).min(12 - sa.abs_diff(sb));
        let (kind, harmony) = match apart {
            0 => ("Conjunction (sign-based)", 0.7),
            1 => ("Semisextile (sign-based)", -0.3),
            2 => ("Sextile (sign-based)", 0.6),
            3 => ("Square (sign-based)", -0.5),
            4 => ("Trine (sign-based)", 0.7),
            6 => ("Opposition (sign-based)", -0.2),
            // Five signs apart is the quincunx distance; treated as strain.
            _ => ("Quincunx (sign-based)", -0.3),
        };
        out.push(SignBond {
            body: name.to_string(),
            signs_apart: apart,
            kind: kind.to_string(),
            harmony,
        });
    }
    out
}

// ─────────────────────────────────────────────────────────────────────────────
// The classic luminary cross-checks
// ─────────────────────────────────────────────────────────────────────────────

/// A classic cross-check between the two charts' lights and personal planets,
/// with the meaning the literature attaches to it.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LuminaryCheck {
    /// Stable id, e.g. "moon-on-sun".
    pub kind: String,
    /// Human description, e.g. "Ana's Moon in Ben's Sun sign".
    pub description: String,
    /// -1 .. +1.
    pub valence: f64,
    /// Plain-language meaning, paraphrased from the literature.
    pub meaning: String,
}

/// The classic cross-checks, both directions, in reading order: Moon on Sun,
/// Sun on Ascendant, Sun opposite Ascendant, Venus with Mars, Mars on Moon,
/// Venus on Ascendant. Meanings paraphrased from the comparison-of-nativities
/// tradition and modern synastry literature.
pub fn luminary_checks(a: &PairChart, b: &PairChart) -> Vec<LuminaryCheck> {
    let mut out = Vec::new();
    let same_sign = |x: f64, y: f64| {
        (x.rem_euclid(360.0) / 30.0).floor() as usize
            == (y.rem_euclid(360.0) / 30.0).floor() as usize
    };

    for (from, to) in [(a, b), (b, a)] {
        // Moon in the same sign as the other's Sun.
        if let (Some(moon), Some(sun)) = (from.body("Moon"), to.body("Sun")) {
            if same_sign(moon, sun) {
                out.push(LuminaryCheck {
                    kind: "moon-on-sun".into(),
                    description: format!("{}'s Moon in {}'s Sun sign", from.label, to.label),
                    valence: 1.0,
                    meaning: "deep mutual understanding; a strong, lasting bond".into(),
                });
            }
        }
        // Sun in the other's Ascendant sign, or opposite it.
        if let (Some(sun), Some(asc)) = (from.body("Sun"), to.asc) {
            if same_sign(sun, asc) {
                out.push(LuminaryCheck {
                    kind: "sun-on-asc".into(),
                    description: format!("{}'s Sun in {}'s Ascendant sign", from.label, to.label),
                    valence: 0.9,
                    meaning: "personalities mesh; happiness and contentment together".into(),
                });
            } else if same_sign(sun, asc + 180.0) {
                out.push(LuminaryCheck {
                    kind: "sun-opposite-asc".into(),
                    description: format!("{}'s Sun opposite {}'s Ascendant", from.label, to.label),
                    valence: 0.6,
                    meaning: "each supplies what the other needs or lacks; good rapport".into(),
                });
            }
        }
        // Venus conjoining the other's Mars by sign.
        if let (Some(venus), Some(mars)) = (from.body("Venus"), to.body("Mars")) {
            if same_sign(venus, mars) {
                out.push(LuminaryCheck {
                    kind: "venus-mars-sign".into(),
                    description: format!("{}'s Venus with {}'s Mars, same sign", from.label, to.label),
                    valence: 0.9,
                    meaning: "passionate, sexually responsive; a stimulating love life".into(),
                });
            }
        }
        // Mars in the other's Moon sign.
        if let (Some(mars), Some(moon)) = (from.body("Mars"), to.body("Moon")) {
            if same_sign(mars, moon) {
                out.push(LuminaryCheck {
                    kind: "mars-on-moon".into(),
                    description: format!("{}'s Mars in {}'s Moon sign", from.label, to.label),
                    valence: -0.2,
                    meaning: "a volatile, high-keyed mix of emotion and desire".into(),
                });
            }
        }
        // Venus in the other's Ascendant sign.
        if let (Some(venus), Some(asc)) = (from.body("Venus"), to.asc) {
            if same_sign(venus, asc) {
                out.push(LuminaryCheck {
                    kind: "venus-on-asc".into(),
                    description: format!("{}'s Venus in {}'s Ascendant sign", from.label, to.label),
                    valence: 0.7,
                    meaning: "the lovers are imaginative and know what pleases each other".into(),
                });
            }
        }
    }
    out
}

// ─────────────────────────────────────────────────────────────────────────────
// Composite enrichment
// ─────────────────────────────────────────────────────────────────────────────

use crate::tropical::charts::CompositeChartReport;

/// One composite body with its sign position, ready to display.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompositePosition {
    pub name: String,
    pub lon: f64,
    pub sign_name: String,
    pub deg_in_sign: u8,
    pub min_in_sign: u8,
}

/// An aspect inside the composite, read like a natal aspect.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompositeAspect {
    pub body_a: String,
    pub body_b: String,
    pub aspect_name: String,
    pub orb_deg: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompositeReading {
    /// The composite bodies with sign positions, in chart order.
    pub positions: Vec<CompositePosition>,
    /// Aspects between the composite bodies, tightest first.
    pub aspects: Vec<CompositeAspect>,
    /// Midpoint bodies per element: fire, earth, air, water.
    pub element_balance: [u8; 4],
    /// Plain-language note on the dominant element, from the literature.
    pub element_note: String,
}

fn deg_min_of(lon: f64) -> (u8, u8) {
    let within = lon.rem_euclid(360.0) % 30.0;
    let mut deg = within.floor() as u8;
    let mut min = ((within % 1.0) * 60.0).round() as u8;
    if min >= 60 {
        deg += 1;
        min -= 60;
    }
    (deg, min)
}

const ELEMENT_OF_SIGN: [usize; 12] = [0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3];
const ELEMENT_NAMES: [&str; 4] = ["fire", "earth", "air", "water"];
const ELEMENT_NOTES: [&str; 4] = [
    "a fire composite runs on enthusiasm, initiative and shared adventure",
    "an earth composite builds something concrete: home, body, money, craft",
    "an air composite lives in conversation, ideas and intellectual connection",
    "a water composite merges feelings and supports deep inner healing",
];

/// Reads a composite chart the way a natal chart is read: the aspects between
/// its bodies and its elemental balance. A composite heavy in air leads to
/// intellectual connection; one heavy in water supports deep inner healing.
pub fn read_composite(report: &CompositeChartReport) -> CompositeReading {
    let positions: Vec<CompositePosition> = report
        .bodies
        .iter()
        .map(|b| {
            let (deg, min) = deg_min_of(b.lon_deg);
            let idx = (b.lon_deg.rem_euclid(360.0) / 30.0).floor() as usize % 12;
            CompositePosition {
                name: b.name.clone(),
                lon: b.lon_deg,
                sign_name: crate::zodiac::sign_name(idx).to_string(),
                deg_in_sign: deg,
                min_in_sign: min,
            }
        })
        .collect();

    let mut aspects = Vec::new();
    for i in 0..positions.len() {
        for j in (i + 1)..positions.len() {
            let abs_d = signed_lon_diff(positions[i].lon, positions[j].lon).abs();
            for &(name, exact, max_orb) in ASPECT_STD {
                let orb = (abs_d - exact).abs();
                if orb <= max_orb {
                    aspects.push(CompositeAspect {
                        body_a: positions[i].name.clone(),
                        body_b: positions[j].name.clone(),
                        aspect_name: name.to_string(),
                        orb_deg: orb,
                    });
                    break;
                }
            }
        }
    }
    aspects.sort_by(|x, y| {
        x.orb_deg
            .partial_cmp(&y.orb_deg)
            .unwrap_or(std::cmp::Ordering::Equal)
    });

    let mut balance = [0u8; 4];
    for p in &positions {
        let idx = (p.lon.rem_euclid(360.0) / 30.0).floor() as usize % 12;
        balance[ELEMENT_OF_SIGN[idx]] += 1;
    }
    let dominant = balance
        .iter()
        .enumerate()
        .max_by_key(|&(_, &n)| n)
        .map(|(i, _)| i)
        .unwrap_or(0);
    let element_note = if balance[dominant] == 0 {
        String::new()
    } else {
        ELEMENT_NOTES[dominant].to_string()
    };

    CompositeReading {
        positions,
        aspects,
        element_balance: balance,
        element_note,
    }
}

/// The element names, for callers labelling [`CompositeReading::element_balance`].
pub const SYNASTRY_ELEMENT_NAMES: [&str; 4] = ELEMENT_NAMES;

// ─────────────────────────────────────────────────────────────────────────────
// Tests
// ─────────────────────────────────────────────────────────────────────────────

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tropical::charts::{CompositeBody, CompositeMethod};

    fn body(name: &str, lon: f64) -> PairBody {
        PairBody {
            id: 0,
            name: name.into(),
            lon,
        }
    }

    fn chart(label: &str, bodies: Vec<PairBody>, asc: Option<f64>) -> PairChart {
        PairChart {
            label: label.into(),
            bodies,
            asc,
        }
    }

    #[test]
    fn contact_valence_matches_tradition() {
        assert!(contact_valence("Venus", "Mars", "Conjunction") > 0.9);
        assert!(contact_valence("Saturn", "Sun", "Conjunction") < 0.5);
        assert!(contact_valence("Sun", "Moon", "Square") < 0.0);
        assert!(contact_valence("Sun", "Moon", "Trine") > 0.9);
        // Tighter orbs weigh more.
        let tight = contact_weight("Sun", "Moon", "Trine", 0.5, 6.0);
        let wide = contact_weight("Sun", "Moon", "Trine", 5.5, 6.0);
        assert!(tight > wide);
    }

    #[test]
    fn sign_bonds_count_signs_apart() {
        // Sun Aries 10° vs Sun Leo 130°: signs 0 and 4, a fire trine distance.
        let a = chart("A", vec![body("Sun", 10.0)], None);
        let b = chart("B", vec![body("Sun", 130.0)], None);
        let bonds = sign_bonds(&a, &b);
        let sun = bonds.iter().find(|x| x.body == "Sun").unwrap();
        assert_eq!(sun.signs_apart, 4);
        assert_eq!(sun.kind, "Trine (sign-based)");

        // Same sign: sign-based conjunction.
        let c = chart("C", vec![body("Sun", 20.0)], None);
        let bonds = sign_bonds(&a, &c);
        assert_eq!(bonds[0].signs_apart, 0);
        assert!(bonds[0].harmony > 0.5);
    }

    #[test]
    fn luminary_moon_on_sun_fires_both_ways() {
        // Ana's Moon in Cancer, Ben's Sun in Cancer.
        let a = chart(
            "Ana",
            vec![body("Moon", 100.0), body("Sun", 20.0)],
            None,
        );
        let b = chart("Ben", vec![body("Sun", 110.0)], None);
        let checks = luminary_checks(&a, &b);
        assert!(checks
            .iter()
            .any(|c| c.kind == "moon-on-sun" && c.description.starts_with("Ana")));
        // Ben's Moon in Ana's Sun sign fires the reverse check.
        let a2 = chart("Ana", vec![body("Sun", 100.0)], None);
        let b2 = chart("Ben", vec![body("Moon", 110.0)], None);
        let checks = luminary_checks(&a2, &b2);
        assert!(checks
            .iter()
            .any(|c| c.kind == "moon-on-sun" && c.description.starts_with("Ben")));
    }

    #[test]
    fn luminary_sun_on_ascendant() {
        // Ana's Sun in Leo; Ben's Ascendant in Leo.
        let a = chart("Ana", vec![body("Sun", 130.0)], None);
        let b = chart("Ben", vec![], Some(135.0));
        let checks = luminary_checks(&a, &b);
        assert!(checks.iter().any(|c| c.kind == "sun-on-asc"));
    }

    #[test]
    fn venus_mars_same_sign_is_passion() {
        let a = chart("A", vec![body("Venus", 100.0)], None);
        let b = chart("B", vec![body("Mars", 110.0)], None);
        let checks = luminary_checks(&a, &b);
        assert!(checks.iter().any(|c| c.kind == "venus-mars-sign" && c.valence > 0.8));
    }

    fn composite(bodies: Vec<(&str, f64)>) -> CompositeChartReport {
        CompositeChartReport {
            method: CompositeMethod::MidpointArmc,
            jd_ut: 0.0,
            lat: 0.0,
            lon: 0.0,
            asc: 0.0,
            mc: 0.0,
            cusps: vec![],
            bodies: bodies
                .into_iter()
                .map(|(name, lon)| CompositeBody {
                    name: name.into(),
                    lon_deg: lon,
                })
                .collect(),
        }
    }

    #[test]
    fn composite_reading_finds_aspects_and_element() {
        // The knowledgebase example: composite Sun 15 Libra (195°).
        // Mars 315 (Aquarius) trines it (120° apart); Venus 196 conjuncts it.
        let c = composite(vec![("Sun", 195.0), ("Mars", 315.0), ("Venus", 196.0)]);
        let r = read_composite(&c);
        assert!(r
            .aspects
            .iter()
            .any(|a| a.body_a == "Sun" && a.body_b == "Venus" && a.aspect_name == "Conjunction"));
        assert!(r
            .aspects
            .iter()
            .any(|a| a.body_a == "Sun" && a.body_b == "Mars" && a.aspect_name == "Trine"));
        let sun = r.positions.iter().find(|p| p.name == "Sun").unwrap();
        assert_eq!(sun.sign_name, "Libra");
        assert_eq!(sun.deg_in_sign, 15);
        // Libra, Aquarius, Libra: all air, so air dominates.
        assert_eq!(r.element_balance[2], 3);
        assert!(r.element_note.contains("air"));
    }
}