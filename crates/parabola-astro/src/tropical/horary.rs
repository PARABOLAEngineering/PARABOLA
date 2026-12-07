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
use crate::tropical::dignity::{
    BoundsProfile, ClassicalPlanet, TriplicityProfile, bounds_ruler, face_lord,
    sign_domicile_lord, triplicity_lords,
};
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

/// The essential dignities by which `host` receives a body sitting at `lon`.
/// Lilly counts domicile, exaltation, triplicity, bound/term and face.
fn reception_kinds(host: ClassicalPlanet, lon: f64) -> Vec<&'static str> {
    let sign = raw_sign(lon);
    let mut kinds = Vec::new();
    if host.owns_sign(sign) {
        kinds.push("domicile");
    }
    if host.exalt_sign_and_deg().0 == sign {
        kinds.push("exaltation");
    }
    let (day_lord, night_lord, _) = triplicity_lords(sign, TriplicityProfile::PtolemaicLilly);
    if host == day_lord || host == night_lord {
        kinds.push("triplicity");
    }
    if bounds_ruler(lon, BoundsProfile::LillyPtolemaic) == host {
        kinds.push("bound");
    }
    if face_lord(lon) == host {
        kinds.push("face");
    }
    kinds
}

/// A body is besieged when it separates from one malefic and applies to the
/// other, with no benefic or luminary ray intervening; we require both contacts
/// to be within 7°.
fn besiegement(aspects: &[&RawAspect], planet: &str) -> Option<(String, String)> {
    let mars = aspects
        .iter()
        .find(|a| involves(a, planet) && other_of(a, planet).eq_ignore_ascii_case("Mars") && a.orb <= 7.0)?;
    let saturn = aspects
        .iter()
        .find(|a| involves(a, planet) && other_of(a, planet).eq_ignore_ascii_case("Saturn") && a.orb <= 7.0)?;
    let separating_mars = !mars.applying;
    let applying_saturn = saturn.applying;
    let separating_saturn = !saturn.applying;
    let applying_mars = mars.applying;
    if (separating_mars && applying_saturn) || (separating_saturn && applying_mars) {
        Some((mars.aspect.clone(), saturn.aspect.clone()))
    } else {
        None
    }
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
            // Refranation belongs to the faster body that turns retrograde
            // before the aspect becomes exact. The two significators are the
            // pair here, so the faster one is the applying body; a slower
            // retrograde planet in the same aspect does not refranate it.
            let querent_speed = querent_body.speed.abs();
            let quesited_speed = quesited_body.speed.abs();
            let applying_is_querent = querent_speed >= quesited_speed;
            let applying_body = if applying_is_querent {
                querent_body
            } else {
                quesited_body
            };
            let applying_planet = if applying_is_querent {
                &querent_planet
            } else {
                &quesited_planet
            };
            if applying_body.retrograde {
                refranation = true;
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
    // significator and applies to the other. The Sun may translate as well as
    // the other planets; only the two significators themselves are excluded.
    let mut translation = false;
    for third in ClassicalPlanet::ALL {
        let pname = third.name();
        if pname.eq_ignore_ascii_case(&querent_planet)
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

    // Collection of light: a third planet applies to both significators,
    // gathering their light rather than carrying it from one to the other.
    let mut collection = false;
    for third in ClassicalPlanet::ALL {
        let pname = third.name();
        if pname.eq_ignore_ascii_case(&querent_planet)
            || pname.eq_ignore_ascii_case(&quesited_planet)
        {
            continue;
        }
        let app_to_q = live_aspects.iter().find(|a| {
            involves(a, pname)
                && other_of(a, pname).eq_ignore_ascii_case(&querent_planet)
                && a.applying
        });
        let app_to_qs = live_aspects.iter().find(|a| {
            involves(a, pname)
                && other_of(a, pname).eq_ignore_ascii_case(&quesited_planet)
                && a.applying
        });
        if let (Some(a), Some(b)) = (app_to_q, app_to_qs) {
            collection = true;
            contacts.push(HoraryContact {
                kind: "collection".to_string(),
                from: pname.to_string(),
                to: format!("{querent_planet} & {quesited_planet}"),
                aspect: format!("{} + {}", a.aspect, b.aspect),
                orb_deg: a.orb.max(b.orb),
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
            if pname.eq_ignore_ascii_case(&querent_planet)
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

    // Besiegement: the Moon (or a significator) separating from one malefic
    // and applying to the other. This is reported as an affliction and does not
    // by itself change the mechanics of perfection.
    let mut besieged: Vec<(String, String, String)> = Vec::new();
    let mut besieged_names: Vec<String> = vec![querent_planet.clone(), quesited_planet.clone()];
    if bodies.iter().any(|b| b.name.eq_ignore_ascii_case("Moon")) {
        besieged_names.push("Moon".to_string());
    }
    besieged_names.sort();
    besieged_names.dedup();
    for name in &besieged_names {
        if let Some((mars_aspect, saturn_aspect)) = besiegement(&live_aspects, name) {
            besieged.push((name.clone(), mars_aspect.clone(), saturn_aspect.clone()));
            contacts.push(HoraryContact {
                kind: "besiegement".to_string(),
                from: name.clone(),
                to: "Mars & Saturn".to_string(),
                aspect: format!("{mars_aspect} / {saturn_aspect}"),
                orb_deg: 0.0,
                applying: false,
            });
        }
    }

    // Mutual reception by any of the five essential dignities.
    let mut reception: Option<String> = None;
    let querent_sign = raw_sign(querent_body.lon);
    let quesited_sign = raw_sign(quesited_body.lon);
    if let (Some(q_pl), Some(qs_pl)) = (
        planet_named(&querent_planet),
        planet_named(&quesited_planet),
    ) {
        let querent_received_by_quesited = reception_kinds(qs_pl, querent_body.lon);
        let quesited_received_by_querent = reception_kinds(q_pl, quesited_body.lon);
        if !querent_received_by_quesited.is_empty() && !quesited_received_by_querent.is_empty() {
            let msg = format!(
                "Mutual reception: {} in {} received by {} ({}) and {} in {} received by {} ({}).",
                querent_planet,
                sign_name(querent_sign),
                quesited_planet,
                querent_received_by_quesited.join(", "),
                quesited_planet,
                sign_name(quesited_sign),
                querent_planet,
                quesited_received_by_querent.join(", "),
            );
            contacts.push(HoraryContact {
                kind: "reception".to_string(),
                from: querent_planet.clone(),
                to: quesited_planet.clone(),
                aspect: format!(
                    "reception: {} / {}",
                    querent_received_by_quesited.join("+"),
                    quesited_received_by_querent.join("+")
                ),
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
    } else if collection {
        "collection"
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
        "collection" => notes.push(
            "A third planet applies to both significators and collects their light: an intermediary gathers the matter and brings it about."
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
    for (name, mars_aspect, saturn_aspect) in &besieged {
        notes.push(format!(
            "{name} is besieged between Mars ({mars_aspect}) and Saturn ({saturn_aspect}): an affliction that obstructs the matter."
        ));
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

    fn body_with_speed(name: &str, lon: f64, speed: f64, retrograde: bool, house: u8) -> RawBody {
        RawBody {
            name: name.to_string(),
            lon,
            speed,
            retrograde,
            house,
            dignity: "peregrine".to_string(),
        }
    }

    fn body(name: &str, lon: f64, retrograde: bool, house: u8) -> RawBody {
        body_with_speed(
            name,
            lon,
            if retrograde { -0.05 } else { 1.0 },
            retrograde,
            house,
        )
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
    fn refranation_requires_the_applying_body_to_be_retrograde() {
        // The faster significator (Venus) applies while retrograde: refranation.
        let bodies = vec![
            body_with_speed("Mars", 45.0, 0.02, false, 1),
            body_with_speed("Venus", 135.0, -1.0, true, 7),
        ];
        let aspects = vec![aspect("Mars", "Venus", "Square", 1.0, true)];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "refranation");
        assert!(j.contacts.iter().any(|c| c.kind == "refranation"));
    }

    #[test]
    fn slower_retrograde_significator_does_not_refranate_a_direct_application() {
        // Mars is retrograde but slower; the direct Venus is applying, so the
        // aspect still perfects and Mars' retrograde state is merely reported.
        let bodies = vec![
            body_with_speed("Mars", 45.0, -0.05, true, 1),
            body_with_speed("Venus", 135.0, 1.0, false, 7),
        ];
        let aspects = vec![aspect("Mars", "Venus", "Square", 1.0, true)];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "perfects");
        assert!(!j.contacts.iter().any(|c| c.kind == "refranation"));
    }

    #[test]
    fn the_sun_can_translate_light() {
        let bodies = vec![
            body("Mars", 45.0, false, 1),
            body("Venus", 200.0, false, 7),
            body("Sun", 70.0, false, 4),
        ];
        let aspects = vec![
            aspect("Mars", "Sun", "Sextile", 3.0, false),
            aspect("Sun", "Venus", "Trine", 1.5, true),
        ];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "translation");
        assert!(j.contacts.iter().any(|c| c.kind == "translation" && c.from == "Sun"));
    }

    #[test]
    fn collection_of_light_when_a_third_applies_to_both_significators() {
        let bodies = vec![
            body("Mars", 45.0, false, 1),
            body("Venus", 200.0, false, 7),
            body("Mercury", 100.0, false, 4),
        ];
        let aspects = vec![
            aspect("Mars", "Mercury", "Square", 2.0, true),
            aspect("Mercury", "Venus", "Opposition", 3.0, true),
        ];
        let j = judge(&bodies, &aspects).unwrap();
        assert_eq!(j.verdict, "collection");
        assert!(j.contacts.iter().any(|c| c.kind == "collection"));
    }

    #[test]
    fn the_moon_besieged_between_mars_and_saturn_is_reported() {
        let bodies = vec![
            body("Mars", 45.0, false, 1),
            body("Venus", 200.0, false, 7),
            body("Moon", 150.0, false, 4),
            body("Saturn", 210.0, false, 8),
        ];
        let aspects = vec![
            aspect("Mars", "Moon", "Conjunction", 4.0, false),
            aspect("Moon", "Saturn", "Opposition", 3.0, true),
        ];
        let j = judge(&bodies, &aspects).unwrap();
        assert!(j.contacts.iter().any(|c| c.kind == "besiegement" && c.from == "Moon"));
        assert!(j.notes.iter().any(|n| n.contains("besieged")));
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

    #[test]
    fn reception_includes_triplicity_as_well_as_domicile() {
        // Mars in Libra is received by Venus by domicile; Venus in Pisces is
        // received by Mars by triplicity (and possibly bound/face).
        let bodies = vec![body("Mars", 200.0, false, 1), body("Venus", 350.0, false, 7)];
        let j = judge(&bodies, &[]).unwrap();
        let msg = j.reception.as_deref().unwrap_or("");
        assert!(msg.contains("Mutual reception"));
        assert!(msg.contains("triplicity"));
        assert!(j
            .contacts
            .iter()
            .any(|c| c.kind == "reception" && c.aspect.contains("triplicity")));
    }
}
