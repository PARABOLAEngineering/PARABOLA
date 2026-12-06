//! Classical horary judgment primitives: translation of light, refranation,
//! prohibition, reception-based perfection, and Moon void-of-course.
//!
//! The module operates on a fully analysed chart (the moment the question is
//! received) and the two significators: the lord of the 1st (querent) and the
//! lord of the quesited house (default 7th). It surfaces whether the matter
//! perfects and by which mechanism.

use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;
use crate::lunations::is_moon_void_of_course;
use crate::tropical::dignity::{ClassicalPlanet, sign_domicile_lord};
use crate::zodiac::sign_name;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HoraryConfig {
    /// House ruling the matter asked about (1..=12). 7th = relationships.
    pub quesited_house: u8,
    /// Consider minor/modern aspects when searching for contacts.
    pub include_minor_aspects: bool,
    /// How many days ahead the "applying" window extends (informational).
    pub time_window_days: f64,
}

impl Default for HoraryConfig {
    fn default() -> Self {
        Self {
            quesited_house: 7,
            include_minor_aspects: false,
            time_window_days: 30.0,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HorarySignificator {
    /// "querent" or "quesited".
    pub role: String,
    pub planet: String,
    pub house: u8,
    pub lon_deg: f64,
    pub dignity: String,
    pub retrograde: bool,
    pub speed_deg_per_day: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HoraryContact {
    /// "aspect" | "translation" | "refranation" | "prohibition" | "reception".
    pub kind: String,
    pub from: String,
    pub to: String,
    pub aspect: String,
    pub orb_deg: f64,
    pub applying: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HoraryJudgment {
    pub querent: HorarySignificator,
    pub quesited: HorarySignificator,
    /// "perfects" | "translation" | "refranation" | "prohibition" | "no perfection".
    pub verdict: String,
    pub contacts: Vec<HoraryContact>,
    pub moon_void_of_course: bool,
    pub reception: Option<String>,
    pub notes: Vec<String>,
}

/// The two significators in a form that is independent of the ephemeris, so the
/// judgment logic can be unit-tested without constructing a full chart.
struct RawBody {
    name: String,
    lon: f64,
    speed: f64,
    retrograde: bool,
    house: u8,
    dignity: String,
}

struct RawAspect {
    a: String,
    b: String,
    aspect: String,
    orb: f64,
    applying: bool,
}

const PTOLEMAIC: [&str; 5] = ["conjunction", "opposition", "trine", "square", "sextile"];

fn is_ptolemaic(aspect: &str) -> bool {
    PTOLEMAIC.iter().any(|p| aspect.eq_ignore_ascii_case(p))
}

fn planet_named(name: &str) -> Option<ClassicalPlanet> {
    ClassicalPlanet::ALL
        .iter()
        .copied()
        .find(|p| p.name().eq_ignore_ascii_case(name))
}

fn owns_or_exalts(planet: ClassicalPlanet, sign: usize) -> bool {
    planet.owns_sign(sign) || planet.exalt_sign_and_deg().0 == sign % 12
}

fn involves(aspect: &RawAspect, planet: &str) -> bool {
    aspect.a.eq_ignore_ascii_case(planet) || aspect.b.eq_ignore_ascii_case(planet)
}

/// The member of the aspect pair that is not `planet`.
fn other_of<'a>(aspect: &'a RawAspect, planet: &str) -> &'a str {
    if aspect.a.eq_ignore_ascii_case(planet) {
        &aspect.b
    } else {
        &aspect.a
    }
}

fn raw_sign(lon: f64) -> usize {
    ((lon.rem_euclid(360.0)) / 30.0).floor() as usize % 12
}

fn build_significator(role: &str, planet: &str, body: &RawBody) -> HorarySignificator {
    HorarySignificator {
        role: role.to_string(),
        planet: planet.to_string(),
        house: body.house,
        lon_deg: body.lon,
        dignity: body.dignity.clone(),
        retrograde: body.retrograde,
        speed_deg_per_day: body.speed,
    }
}

fn judge_from_raw(
    querent_house_sign: usize,
    quesited_house_sign: usize,
    bodies: &[RawBody],
    aspects: &[RawAspect],
    config: &HoraryConfig,
    moon_void_of_course: bool,
) -> Result<HoraryJudgment, String> {
    let querent_planet = sign_domicile_lord(querent_house_sign).name().to_string();
    let quesited_planet = sign_domicile_lord(quesited_house_sign).name().to_string();

    let querent_body = bodies
        .iter()
        .find(|b| b.name.eq_ignore_ascii_case(&querent_planet))
        .ok_or_else(|| format!("querent significator {querent_planet} is absent from the chart"))?;
    let quesited_body = bodies
        .iter()
        .find(|b| b.name.eq_ignore_ascii_case(&quesited_planet))
        .ok_or_else(|| {
            format!("quesited significator {quesited_planet} is absent from the chart")
        })?;

    let live_aspects: Vec<&RawAspect> = aspects
        .iter()
        .filter(|a| config.include_minor_aspects || is_ptolemaic(&a.aspect))
        .collect();

    let mut contacts: Vec<HoraryContact> = Vec::new();
    let mut refranation = false;
    let mut clean_direct = false;
    let mut direct_applying = false;
    let mut best_direct_orb = f64::INFINITY;

    // Direct contacts between the two significators.
    for a in &live_aspects {
        let is_querent = involves(a, &querent_planet);
        let is_quesited = involves(a, &quesited_planet);
        if !(is_querent && is_quesited) {
            continue;
        }
        if a.applying {
            direct_applying = true;
            best_direct_orb = best_direct_orb.min(a.orb);
        }
        contacts.push(HoraryContact {
            kind: "aspect".to_string(),
            from: a.a.clone(),
            to: a.b.clone(),
            aspect: a.aspect.clone(),
            orb_deg: a.orb,
            applying: a.applying,
        });
        if a.applying {
            if querent_body.retrograde || quesited_body.retrograde {
                refranation = true;
                let applying_planet = if querent_body.retrograde {
                    &querent_planet
                } else {
                    &quesited_planet
                };
                contacts.push(HoraryContact {
                    kind: "refranation".to_string(),
                    from: applying_planet.clone(),
                    to: other_of(a, applying_planet).to_string(),
                    aspect: a.aspect.clone(),
                    orb_deg: a.orb,
                    applying: true,
                });
            } else {
                clean_direct = true;
            }
        }
    }

    // Translation of light: a third classical planet separates from one
    // significator and applies to the other.
    let mut translation = false;
    for third in ClassicalPlanet::ALL {
        let pname = third.name();
        if pname.eq_ignore_ascii_case("Sun")
            || pname.eq_ignore_ascii_case(&querent_planet)
            || pname.eq_ignore_ascii_case(&quesited_planet)
        {
            continue;
        }
        let sep_from_q = live_aspects.iter().find(|a| {
            involves(a, pname)
                && other_of(a, pname).eq_ignore_ascii_case(&querent_planet)
                && !a.applying
        });
        let app_to_qs = live_aspects.iter().find(|a| {
            involves(a, pname)
                && other_of(a, pname).eq_ignore_ascii_case(&quesited_planet)
                && a.applying
        });
        let sep_from_qs = live_aspects.iter().find(|a| {
            involves(a, pname)
                && other_of(a, pname).eq_ignore_ascii_case(&quesited_planet)
                && !a.applying
        });
        let app_to_q = live_aspects.iter().find(|a| {
            involves(a, pname)
                && other_of(a, pname).eq_ignore_ascii_case(&querent_planet)
                && a.applying
        });

        let applying = if sep_from_q.is_some() && app_to_qs.is_some() {
            Some((app_to_qs.unwrap(), &quesited_planet))
        } else if sep_from_qs.is_some() && app_to_q.is_some() {
            Some((app_to_q.unwrap(), &querent_planet))
        } else {
            None
        };
        if let Some((a, target)) = applying {
            translation = true;
            contacts.push(HoraryContact {
                kind: "translation".to_string(),
                from: pname.to_string(),
                to: target.clone(),
                aspect: a.aspect.clone(),
                orb_deg: a.orb,
                applying: true,
            });
        }
    }

    // Prohibition: a third planet applies to a significator more closely than
    // the significators apply to each other.
    let mut prohibition = false;
    if direct_applying && best_direct_orb.is_finite() {
        'outer: for third in ClassicalPlanet::ALL {
            let pname = third.name();
            if pname.eq_ignore_ascii_case("Sun")
                || pname.eq_ignore_ascii_case(&querent_planet)
                || pname.eq_ignore_ascii_case(&quesited_planet)
            {
                continue;
            }
            for a in &live_aspects {
                if !a.applying || !involves(a, pname) {
                    continue;
                }
                let other = other_of(a, pname);
                let is_sig = other.eq_ignore_ascii_case(&querent_planet)
                    || other.eq_ignore_ascii_case(&quesited_planet);
                if is_sig && a.orb < best_direct_orb {
                    prohibition = true;
                    contacts.push(HoraryContact {
                        kind: "prohibition".to_string(),
                        from: pname.to_string(),
                        to: other.to_string(),
                        aspect: a.aspect.clone(),
                        orb_deg: a.orb,
                        applying: true,
                    });
                    break 'outer;
                }
            }
        }
    }

    // Mutual reception by domicile or exaltation.
    let mut reception: Option<String> = None;
    let querent_sign = raw_sign(querent_body.lon);
    let quesited_sign = raw_sign(quesited_body.lon);
    if let (Some(q_pl), Some(qs_pl)) = (
        planet_named(&querent_planet),
        planet_named(&quesited_planet),
    ) {
        let querent_in_quesited = owns_or_exalts(qs_pl, querent_sign);
        let quesited_in_querent = owns_or_exalts(q_pl, quesited_sign);
        if querent_in_quesited && quesited_in_querent {
            let msg = format!(
                "Mutual reception: {} in {} and {} in {}.",
                querent_planet,
                sign_name(querent_sign),
                quesited_planet,
                sign_name(quesited_sign)
            );
            contacts.push(HoraryContact {
                kind: "reception".to_string(),
                from: querent_planet.clone(),
                to: quesited_planet.clone(),
                aspect: "reception".to_string(),
                orb_deg: 0.0,
                applying: false,
            });
            reception = Some(msg);
        }
    }

    let verdict = if refranation && !clean_direct {
        "refranation"
    } else if prohibition && !clean_direct {
        "prohibition"
    } else if clean_direct {
        "perfects"
    } else if translation {
        "translation"
    } else {
        "no perfection"
    }
    .to_string();

    let mut notes = Vec::new();
    match verdict.as_str() {
        "perfects" => notes.push(format!(
            "{querent_planet} applies to {quesited_planet}: the significators perfect the matter directly."
        )),
        "refranation" => notes.push(
            "A significator applies to the other while retrograde: refranation, the matter is withdrawn or reversed."
                .to_string(),
        ),
        "prohibition" => notes.push(
            "A third planet reaches a significator sooner than the significators reach each other: prohibition interrupts perfection."
                .to_string(),
        ),
        "translation" => notes.push(
            "A third planet carries the light between the significators: the matter perfects through an intermediary."
                .to_string(),
        ),
        _ => notes.push(
            "The significators form no applying Ptolemaic contact, so the matter does not perfect."
                .to_string(),
        ),
    }
    if let Some(r) = &reception {
        notes.push(r.clone());
    }
    if moon_void_of_course {
        notes.push(
            "The Moon is void of course: little will come of the matter without a new initiative."
                .to_string(),
        );
    }
    for (role, body) in [("Querent", querent_body), ("Quesited", quesited_body)] {
        let state = if body.retrograde {
            "retrograde"
        } else {
            "direct"
        };
        notes.push(format!(
            "{role} significator {} is in {} ({state}, {:.2}°/day).",
            if role == "Querent" {
                &querent_planet
            } else {
                &quesited_planet
            },
            sign_name(raw_sign(body.lon)),
            body.speed
        ));
    }

    Ok(HoraryJudgment {
        querent: build_significator("querent", &querent_planet, querent_body),
        quesited: build_significator("quesited", &quesited_planet, quesited_body),
        verdict,
        contacts,
        moon_void_of_course,
        reception,
        notes,
    })
}

/// Judge a horary chart from a fully analysed moment.
pub fn judge_horary(
    chart: &FullChartAnalysis,
    config: &HoraryConfig,
) -> Result<HoraryJudgment, String> {
    let house_sign = |house: u8| -> usize {
        let idx = (house as usize).saturating_sub(1);
        if chart.cusps.len() >= 12 {
            raw_sign(chart.cusps[idx])
        } else if idx == 0 {
            raw_sign(chart.asc)
        } else {
            (raw_sign(chart.asc) + idx) % 12
        }
    };

    let querent_house_sign = house_sign(1);
    let quesited_house_sign = house_sign(config.quesited_house.clamp(1, 12));

    let bodies: Vec<RawBody> = chart
        .planets
        .iter()
        .map(|p| RawBody {
            name: p.name.clone(),
            lon: p.lon,
            speed: p.speed_lon,
            retrograde: p.is_retrograde,
            house: p.house,
            dignity: p.dignity.clone().unwrap_or_else(|| "peregrine".to_string()),
        })
        .collect();

    let aspects: Vec<RawAspect> = chart
        .aspects
        .iter()
        .map(|a| RawAspect {
            a: a.body_a.clone(),
            b: a.body_b.clone(),
            aspect: a.aspect_name.clone(),
            orb: a.orb_deg,
            applying: a.is_applying,
        })
        .collect();

    let moon_voc = is_moon_void_of_course(chart.jd_ut);

    judge_from_raw(
        querent_house_sign,
        quesited_house_sign,
        &bodies,
        &aspects,
        config,
        moon_voc,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn body(name: &str, lon: f64, retrograde: bool, house: u8) -> RawBody {
        RawBody {
            name: name.to_string(),
            lon,
            speed: if retrograde { -0.05 } else { 1.0 },
            retrograde,
            house,
            dignity: "peregrine".to_string(),
        }
    }

    fn aspect(a: &str, b: &str, kind: &str, orb: f64, applying: bool) -> RawAspect {
        RawAspect {
            a: a.to_string(),
            b: b.to_string(),
            aspect: kind.to_string(),
            orb,
            applying,
        }
    }

    // Aries (0) is ruled by Mars, Libra (6) by Venus.
    fn judge(bodies: &[RawBody], aspects: &[RawAspect]) -> Result<HoraryJudgment, String> {
        let config = HoraryConfig::default();
        judge_from_raw(0, 6, bodies, aspects, &config, false)
    }

    #[test]
    fn applying_sextile_between_significators_perfects() {
        let bodies = vec![body("Mars", 45.0, false, 1), body("Venus", 105.0, false, 7)];
        let aspects = vec![aspect("Mars", "Venus", "Sextile", 2.0, true)];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "perfects");
        assert_eq!(j.querent.planet, "Mars");
        assert_eq!(j.quesited.planet, "Venus");
    }

    #[test]
    fn translation_of_light_by_third_planet() {
        let bodies = vec![
            body("Mars", 45.0, false, 1),
            body("Venus", 200.0, false, 7),
            body("Mercury", 70.0, false, 4),
        ];
        let aspects = vec![
            aspect("Mars", "Mercury", "Sextile", 3.0, false),
            aspect("Mercury", "Venus", "Trine", 1.5, true),
        ];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "translation");
        assert!(j.contacts.iter().any(|c| c.kind == "translation"));
    }

    #[test]
    fn retrograde_significator_refranates() {
        let bodies = vec![body("Mars", 45.0, true, 1), body("Venus", 135.0, false, 7)];
        let aspects = vec![aspect("Mars", "Venus", "Square", 1.0, true)];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "refranation");
    }

    #[test]
    fn no_aspects_does_not_perfect() {
        let bodies = vec![body("Mars", 45.0, false, 1), body("Venus", 200.0, false, 7)];
        let j = judge(&bodies, &[]).unwrap();
        assert_eq!(j.verdict, "no perfection");
    }

    #[test]
    fn mutual_reception_is_reported() {
        // Mars in Libra (Venus' domicile) and Venus in Aries (Mars' domicile).
        let bodies = vec![body("Mars", 200.0, false, 1), body("Venus", 10.0, false, 7)];
        let j = judge(&bodies, &[]).unwrap();
        assert!(j.reception.is_some());
        assert!(j.contacts.iter().any(|c| c.kind == "reception"));
        // Reception alone never perfects.
        assert_eq!(j.verdict, "no perfection");
    }
}
