//! Classical Parashari Yogas & Arishtas with 5-state strength qualification
//! (`StrictlySatisfied`, `PartiallySatisfied`, `Modified`, `Cancelled`, `NotSatisfied`),
//! explicit BPHS Neecha Bhanga clauses, and classical citations.

use laminar_one::bindings::{SE_MEAN_NODE, SE_TRUE_NODE};
use crate::zodiac::sign_of;
use laminar_one::geom::mod_360;
use serde::{Deserialize, Serialize};

use crate::chart_calc::FullChartAnalysis;
use crate::vedic::Graha;
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum YogaStatus {
    StrictlySatisfied,
    PartiallySatisfied,
    Modified,
    Cancelled,
    NotSatisfied,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct YogaEvaluation {
    pub id: String,
    pub name: String,
    pub category: String,
    pub status: YogaStatus,
    pub classical_citation: String,
    pub participants: Vec<String>,
    pub rationale: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub clauses: Vec<String>,
    pub rajayoga_promoted: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct YogasReport {
    pub jd_ut: f64,
    pub asc_sign: usize,
    pub yogas: Vec<YogaEvaluation>,
    pub active_count: usize,
}

#[inline]
fn house_delta(from_sign: usize, to_sign: usize) -> usize {
    ((to_sign as i32 - from_sign as i32).rem_euclid(12) as usize) + 1
}

#[inline]
fn angular_sep(a: f64, b: f64) -> f64 {
    let d = (mod_360(a) - mod_360(b)).abs();
    if d > 180.0 { 360.0 - d } else { d }
}

fn graha_aspects_sign(g: Graha, g_sign: usize, target_sign: usize) -> bool {
    let h = house_delta(g_sign, target_sign);
    match g {
        Graha::Mars => matches!(h, 4 | 7 | 8),
        Graha::Jupiter => matches!(h, 5 | 7 | 9),
        Graha::Saturn => matches!(h, 3 | 7 | 10),
        _ => h == 7,
    }
}

fn is_combust(g: Graha, lon: f64, sun_lon: f64, retro: bool) -> bool {
    g != Graha::Sun && angular_sep(lon, sun_lon) <= g.combustion_orb(retro)
}

pub fn evaluate_yogas_raw(
    jd_ut: f64,
    asc_sign: usize,
    lons: &[f64; 7],
    rahu_lon: f64,
    ketu_lon: f64,
    retro: &[bool; 7],
) -> YogasReport {
    let signs: [usize; 7] = std::array::from_fn(|i| sign_of(lons[i]));
    let sun_lon = lons[0];
    let sun_sign = signs[0];
    let moon_sign = signs[1];
    let combust: [bool; 7] = std::array::from_fn(|i| is_combust(Graha::ALL[i], lons[i], sun_lon, retro[i]));

    let mut yogas = Vec::new();

    // 1. Pancha Mahapurusha Yogas (Mars, Mercury, Jupiter, Venus, Saturn)
    const MAHAPURUSHA: [(Graha, &str, &str); 5] = [
        (Graha::Mars, "ruchaka", "Ruchaka Yoga"),
        (Graha::Mercury, "bhadra", "Bhadra Yoga"),
        (Graha::Jupiter, "hamsa", "Hamsa Yoga"),
        (Graha::Venus, "malavya", "Malavya Yoga"),
        (Graha::Saturn, "shasha", "Shasha Yoga"),
    ];
    for (g, id, name) in MAHAPURUSHA {
        let s = signs[g.idx()];
        let h_asc = house_delta(asc_sign, s);
        let h_moon = house_delta(moon_sign, s);
        let dignified = g.owns_sign(s) || g.exalt_sign() == s || g.is_moolatrikona_d1(lons[g.idx()]);
        let in_kendra_asc = matches!(h_asc, 1 | 4 | 7 | 10);
        let in_kendra_moon = matches!(h_moon, 1 | 4 | 7 | 10);

        let deeply_combust = g != Graha::Sun && angular_sep(lons[g.idx()], sun_lon) <= 8.5;
        let (status, rationale) = if dignified && in_kendra_asc {
            if deeply_combust {
                (YogaStatus::Modified, format!("{} in own/exalted sign {} (H{h_asc}) but deeply combust", g.name(), SIGN_NAMES[s]))
            } else {
                (YogaStatus::StrictlySatisfied, format!("{} in own/exalted sign {} in Kendra H{h_asc} from Lagna", g.name(), SIGN_NAMES[s]))
            }
        } else if dignified && in_kendra_moon {
            (YogaStatus::PartiallySatisfied, format!("{} in own/exalted sign {} in Kendra from Moon only", g.name(), SIGN_NAMES[s]))
        } else {
            (YogaStatus::NotSatisfied, format!("{} in {} (H{h_asc}) does not meet Mahapurusha Kendra + dignity criteria", g.name(), SIGN_NAMES[s]))
        };
        yogas.push(YogaEvaluation {
            id: id.into(),
            name: name.into(),
            category: "Pancha Mahapurusha".into(),
            status,
            classical_citation: "BPHS Ch. 75.1-2; Phaladeepika Ch. 6".into(),
            participants: vec![g.name().into()],
            rationale,
            clauses: Vec::new(),
            rajayoga_promoted: false,
        });
    }

    // 2. Neecha Bhanga per debilitated Graha
    for g in Graha::ALL {
        let s = signs[g.idx()];
        if s != g.debil_sign() {
            continue;
        }
        let deb_lord = Graha::sign_lord(s);
        // Planet exalted in `s` (whose exalt_sign == s)
        let exalt_guest_opt = Graha::ALL.into_iter().find(|p| p.exalt_sign() == s);
        let exalt_own_lord = Graha::ALL.into_iter().find(|p| p.owns_sign(g.exalt_sign()));

        let mut clauses = Vec::new();
        if matches!(house_delta(asc_sign, signs[deb_lord.idx()]), 1 | 4 | 7 | 10)
            || matches!(house_delta(moon_sign, signs[deb_lord.idx()]), 1 | 4 | 7 | 10)
        {
            clauses.push(format!("Clause 1: Dispositor {} in Kendra from Lagna/Moon", deb_lord.name()));
        }
        if let Some(guest) = exalt_guest_opt {
            if matches!(house_delta(asc_sign, signs[guest.idx()]), 1 | 4 | 7 | 10)
                || matches!(house_delta(moon_sign, signs[guest.idx()]), 1 | 4 | 7 | 10)
                || signs[guest.idx()] == s
            {
                clauses.push(format!("Clause 2: Planet exalted in {} ({}) is in Kendra or conjoined", SIGN_NAMES[s], guest.name()));
            }
        }
        if let Some(ex_lord) = exalt_own_lord {
            if matches!(house_delta(asc_sign, signs[ex_lord.idx()]), 1 | 4 | 7 | 10)
                || matches!(house_delta(moon_sign, signs[ex_lord.idx()]), 1 | 4 | 7 | 10)
            {
                clauses.push(format!("Clause 2b: Lord of exaltation sign ({}) is in Kendra from Lagna/Moon", ex_lord.name()));
            }
        }
        if graha_aspects_sign(deb_lord, signs[deb_lord.idx()], s) {
            clauses.push(format!("Clause 3: Dispositor {} aspects debilitated {}", deb_lord.name(), g.name()));
        }
        if let Some(guest) = exalt_guest_opt {
            if graha_aspects_sign(g, s, signs[guest.idx()]) && graha_aspects_sign(guest, signs[guest.idx()], s) {
                clauses.push(format!("Clause 4: Mutual aspect with {}", guest.name()));
            }
        }

        let in_kendra = matches!(house_delta(asc_sign, s), 1 | 4 | 7 | 10);
        let (status, rj) = if !clauses.is_empty() {
            (YogaStatus::StrictlySatisfied, in_kendra || clauses.len() >= 2)
        } else {
            (YogaStatus::NotSatisfied, false)
        };
        yogas.push(YogaEvaluation {
            id: format!("neecha_bhanga_{}", g.name().to_ascii_lowercase()),
            name: format!("Neecha Bhanga ({})", g.name()),
            category: "Dignity Cancellation".into(),
            status,
            classical_citation: "Phaladeepika Ch. 7.26-30; Uttara Kalamrita".into(),
            participants: vec![g.name().into(), deb_lord.name().into()],
            rationale: if clauses.is_empty() {
                format!("{} debilitated in {} with no classical cancellation", g.name(), SIGN_NAMES[s])
            } else {
                format!("{} debilitation in {} cancelled by {} clause(s)", g.name(), SIGN_NAMES[s], clauses.len())
            },
            clauses,
            rajayoga_promoted: rj,
        });
    }

    // 3. Budhaditya Yoga (Sun + Mercury same sign)
    let (budh_status, budh_rat) = if sun_sign == signs[3] {
        let sep = angular_sep(lons[0], lons[3]);
        if sun_sign == Graha::Sun.debil_sign() || combust[3] || sep < 8.0 {
            (YogaStatus::Modified, format!("Sun + Mercury in {} (sep {sep:.2}°): present but Modified by combustion/debilitation", SIGN_NAMES[sun_sign]))
        } else {
            (YogaStatus::StrictlySatisfied, format!("Sun + Mercury well-placed in {} (sep {sep:.2}°)", SIGN_NAMES[sun_sign]))
        }
    } else {
        (YogaStatus::NotSatisfied, "Sun and Mercury in different signs".into())
    };
    yogas.push(YogaEvaluation {
        id: "budhaditya".into(),
        name: "Budhaditya Yoga".into(),
        category: "Solar-Intellectual".into(),
        status: budh_status,
        classical_citation: "BPHS / Phaladeepika".into(),
        participants: vec!["Sun".into(), "Mercury".into()],
        rationale: budh_rat,
        clauses: Vec::new(),
        rajayoga_promoted: false,
    });

    // 4. Gajakesari Yoga (Jupiter in Kendra from Moon)
    let jup_from_moon = house_delta(moon_sign, signs[4]);
    let (gk_status, gk_rat) = if matches!(jup_from_moon, 1 | 4 | 7 | 10) {
        if signs[4] == Graha::Jupiter.debil_sign() || combust[4] {
            (YogaStatus::Modified, format!("Jupiter in H{jup_from_moon} from Moon, Modified by debilitation/combustion"))
        } else {
            (YogaStatus::StrictlySatisfied, format!("Jupiter in Kendra H{jup_from_moon} from Moon"))
        }
    } else {
        (YogaStatus::NotSatisfied, format!("Jupiter in H{jup_from_moon} from Moon (non-Kendra)"))
    };
    yogas.push(YogaEvaluation {
        id: "gajakesari".into(),
        name: "Gajakesari Yoga".into(),
        category: "Lunar Kendra".into(),
        status: gk_status,
        classical_citation: "Phaladeepika Ch. 6.4".into(),
        participants: vec!["Moon".into(), "Jupiter".into()],
        rationale: gk_rat,
        clauses: Vec::new(),
        rajayoga_promoted: false,
    });

    // 5. Chandra-Mangala Yoga (Moon + Mars conjunct or 7th mutual aspect)
    let ma_from_mo = house_delta(moon_sign, signs[2]);
    let cm_status = if ma_from_mo == 1 || ma_from_mo == 7 {
        YogaStatus::StrictlySatisfied
    } else {
        YogaStatus::NotSatisfied
    };
    yogas.push(YogaEvaluation {
        id: "chandra_mangala".into(),
        name: "Chandra-Mangala Yoga".into(),
        category: "Wealth".into(),
        status: cm_status,
        classical_citation: "Brihat Jataka Ch. 13".into(),
        participants: vec!["Moon".into(), "Mars".into()],
        rationale: format!("Mars in H{ma_from_mo} from Moon"),
        clauses: Vec::new(),
        rajayoga_promoted: false,
    });

    // 6. Sunapha / Anapha / Durudhara / Kemadruma (houses 2 & 12 from Moon, excluding Sun)
    let in_2nd_from_moon: Vec<String> = [2usize, 3, 4, 5, 6]
        .iter()
        .filter(|&&i| signs[i] == (moon_sign + 1) % 12)
        .map(|&i| Graha::ALL[i].name().to_string())
        .collect();
    let in_12th_from_moon: Vec<String> = [2usize, 3, 4, 5, 6]
        .iter()
        .filter(|&&i| signs[i] == (moon_sign + 11) % 12)
        .map(|&i| Graha::ALL[i].name().to_string())
        .collect();
    let non_sun_2nd = !in_2nd_from_moon.is_empty();
    let non_sun_12th = !in_12th_from_moon.is_empty();
    let both_sides = non_sun_2nd && non_sun_12th;

    // Sunapha (2nd from Moon), Anapha (12th from Moon), Durudhara (both).
    // The three are mutually exclusive: when both houses are occupied the
    // combination is Durudhara, not Sunapha and Anapha at once.
    let moon_side_yogas: [(&str, &str, bool, Vec<String>, &str); 3] = [
        (
            "sunapha",
            "Sunapha Yoga",
            non_sun_2nd && !both_sides,
            in_2nd_from_moon.clone(),
            "Planets other than the Sun occupy the 2nd from the Moon: gains through one's own effort.",
        ),
        (
            "anapha",
            "Anapha Yoga",
            non_sun_12th && !both_sides,
            in_12th_from_moon.clone(),
            "Planets other than the Sun occupy the 12th from the Moon: renunciation, refinement and expenditure.",
        ),
        (
            "durudhara",
            "Durudhara Yoga",
            both_sides,
            in_2nd_from_moon.iter().chain(in_12th_from_moon.iter()).cloned().collect(),
            "Planets occupy both the 2nd and 12th from the Moon: comforts, resources and support on both sides.",
        ),
    ];
    for (id, name, hit, participants, meaning) in moon_side_yogas {
        yogas.push(YogaEvaluation {
            id: id.into(),
            name: name.into(),
            category: "Chandra Yoga".into(),
            status: if hit {
                YogaStatus::StrictlySatisfied
            } else {
                YogaStatus::NotSatisfied
            },
            classical_citation: "BPHS Ch. 36 / Brihat Jataka Ch. 13 / Horasara".into(),
            participants,
            rationale: meaning.into(),
            clauses: Vec::new(),
            rajayoga_promoted: false,
        });
    }
    let kemadruma_status = if !non_sun_2nd && !non_sun_12th {
        let kendra_support = (0..7).any(|i| i != 1 && (matches!(house_delta(asc_sign, signs[i]), 1 | 4 | 7 | 10) || matches!(house_delta(moon_sign, signs[i]), 1 | 4 | 7 | 10)));
        if kendra_support { YogaStatus::Cancelled } else { YogaStatus::StrictlySatisfied }
    } else {
        YogaStatus::NotSatisfied
    };
    yogas.push(YogaEvaluation {
        id: "kemadruma".into(),
        name: "Kemadruma Yoga".into(),
        category: "Arishta".into(),
        status: kemadruma_status,
        classical_citation: "BPHS / Brihat Jataka Ch. 13".into(),
        participants: vec!["Moon".into()],
        rationale: format!("2nd from Moon occupied={non_sun_2nd}, 12th={non_sun_12th}"),
        clauses: Vec::new(),
        rajayoga_promoted: false,
    });

    // 6b. Adhi Yoga — the three natural benefics in the 6th, 7th or 8th from
    // the Moon or from the Lagna (BPHS; Bepin Behari).
    let benefics = [Graha::Mercury, Graha::Jupiter, Graha::Venus];
    let benefic_houses = |from_sign: usize| -> Vec<String> {
        benefics
            .iter()
            .filter(|g| matches!(house_delta(from_sign, signs[g.idx()]), 6 | 7 | 8))
            .map(|g| g.name().to_string())
            .collect()
    };
    let adhi_from_moon = benefic_houses(moon_sign);
    let adhi_from_asc = benefic_houses(asc_sign);
    let adhi_best = if adhi_from_moon.len() >= adhi_from_asc.len() {
        adhi_from_moon
    } else {
        adhi_from_asc
    };
    let adhi_status = match adhi_best.len() {
        3 => YogaStatus::StrictlySatisfied,
        2 => YogaStatus::PartiallySatisfied,
        _ => YogaStatus::NotSatisfied,
    };
    yogas.push(YogaEvaluation {
        id: "adhi".into(),
        name: "Adhi Yoga".into(),
        category: "Rajayoga".into(),
        status: adhi_status,
        classical_citation: "BPHS Ch. 36 / Bepin Behari".into(),
        participants: adhi_best.clone(),
        rationale: if adhi_best.is_empty() {
            "No natural benefic in the 6th–8th from Moon or Lagna".into()
        } else {
            format!(
                "{} benefic(s) in the 6th–8th from the stronger of Moon/Lagna",
                adhi_best.len()
            )
        },
        clauses: Vec::new(),
        rajayoga_promoted: adhi_status == YogaStatus::StrictlySatisfied,
    });

    // 6c. Amala Yoga — a natural benefic in the 10th from the Moon or Lagna.
    let amala_hits: Vec<String> = benefics
        .iter()
        .filter(|g| {
            let s = signs[g.idx()];
            house_delta(moon_sign, s) == 10 || house_delta(asc_sign, s) == 10
        })
        .map(|g| g.name().to_string())
        .collect();
    yogas.push(YogaEvaluation {
        id: "amala".into(),
        name: "Amala Yoga".into(),
        category: "Rajayoga".into(),
        status: if amala_hits.is_empty() {
            YogaStatus::NotSatisfied
        } else {
            YogaStatus::StrictlySatisfied
        },
        classical_citation: "BPHS / Saravali".into(),
        participants: amala_hits.clone(),
        rationale: if amala_hits.is_empty() {
            "No benefic in the 10th from Moon or Lagna".into()
        } else {
            format!("{} in the 10th from Moon or Lagna gives lasting fame", amala_hits.join(", "))
        },
        clauses: Vec::new(),
        rajayoga_promoted: !amala_hits.is_empty(),
    });

    // 6d. Kamala (Abja) Yoga — all seven grahas in the four kendras.
    let all_in_kendras = (0..7).all(|i| matches!(house_delta(asc_sign, signs[i]), 1 | 4 | 7 | 10));
    let kendra_count = (0..7)
        .filter(|&i| matches!(house_delta(asc_sign, signs[i]), 1 | 4 | 7 | 10))
        .count();
    yogas.push(YogaEvaluation {
        id: "kamala".into(),
        name: "Kamala (Abja) Yoga".into(),
        category: "Rajayoga".into(),
        status: if all_in_kendras {
            YogaStatus::StrictlySatisfied
        } else if kendra_count >= 5 {
            YogaStatus::PartiallySatisfied
        } else {
            YogaStatus::NotSatisfied
        },
        classical_citation: "Saravali / Brihat Jataka".into(),
        participants: if all_in_kendras {
            Graha::ALL.iter().map(|g| g.name().to_string()).collect()
        } else {
            Vec::new()
        },
        rationale: format!("{kendra_count} of 7 grahas in kendras from the Lagna"),
        clauses: Vec::new(),
        rajayoga_promoted: all_in_kendras,
    });

    // 7. Vipareeta Raja Yogas (Phaladeepika Ch. 6.63-67: 6th lord in 6th, 8th lord in 8th, 12th lord in 12th)
    for &(h_lord_house, id, name) in &[(6usize, "harsha", "Harsha Yoga"), (8, "sarala", "Sarala Yoga"), (12, "vimala", "Vimala Yoga")] {
        let s_house = (asc_sign + h_lord_house - 1) % 12;
        let lord = Graha::sign_lord(s_house);
        let lord_house = house_delta(asc_sign, signs[lord.idx()]);
        let st = if lord_house == h_lord_house {
            YogaStatus::StrictlySatisfied
        } else {
            YogaStatus::NotSatisfied
        };
        yogas.push(YogaEvaluation {
            id: id.into(),
            name: name.into(),
            category: "Vipareeta Raja".into(),
            status: st,
            classical_citation: "Phaladeepika Ch. 6.63-67".into(),
            participants: vec![lord.name().into()],
            rationale: format!("H{h_lord_house} lord {} in H{lord_house}", lord.name()),
            clauses: Vec::new(),
            rajayoga_promoted: false,
        });
    }

    // 8. Kendra-Trikona Raja Yoga & Dhana Yoga check (conjunction or mutual aspect)
    let kendra_lords: Vec<Graha> = [1usize, 4, 7, 10].iter().map(|&h| Graha::sign_lord((asc_sign + h - 1) % 12)).collect();
    let trikona_lords: Vec<Graha> = [1usize, 5, 9].iter().map(|&h| Graha::sign_lord((asc_sign + h - 1) % 12)).collect();
    let mut raj_pairs = Vec::new();
    for &kl in &kendra_lords {
        for &tl in &trikona_lords {
            if kl == tl { continue; }
            let sk = signs[kl.idx()];
            let st = signs[tl.idx()];
            if sk == st || (graha_aspects_sign(kl, sk, st) && graha_aspects_sign(tl, st, sk)) {
                raj_pairs.push(format!("{}-{}", kl.name(), tl.name()));
            }
        }
    }
    raj_pairs.sort();
    raj_pairs.dedup();
    yogas.push(YogaEvaluation {
        id: "kendra_trikona_rajayoga".into(),
        name: "Kendra-Trikona Rajayoga".into(),
        category: "Rajayoga".into(),
        status: if raj_pairs.is_empty() { YogaStatus::NotSatisfied } else { YogaStatus::StrictlySatisfied },
        classical_citation: "BPHS Ch. 41".into(),
        participants: raj_pairs.clone(),
        rationale: if raj_pairs.is_empty() { "No Kendra/Trikona lord linkage found".into() } else { format!("Linked Kendra-Trikona pairs: {}", raj_pairs.join(", ")) },
        clauses: raj_pairs,
        rajayoga_promoted: false,
    });

    let l2 = Graha::sign_lord((asc_sign + 1) % 12);
    let l11 = Graha::sign_lord((asc_sign + 10) % 12);
    let l5 = Graha::sign_lord((asc_sign + 4) % 12);
    let l9 = Graha::sign_lord((asc_sign + 8) % 12);
    let dhana_hit = [l2, l11].iter().any(|&w| [l5, l9].iter().any(|&t| w != t && signs[w.idx()] == signs[t.idx()]));
    yogas.push(YogaEvaluation {
        id: "dhana_yoga".into(),
        name: "Dhana Yoga".into(),
        category: "Wealth".into(),
        status: if dhana_hit { YogaStatus::StrictlySatisfied } else { YogaStatus::NotSatisfied },
        classical_citation: "BPHS Ch. 41".into(),
        participants: vec![l2.name().into(), l11.name().into(), l5.name().into(), l9.name().into()],
        rationale: if dhana_hit { "Wealth lord (2/11) conjoined Trikona lord (5/9)".into() } else { "No 2/11-5/9 lord conjunction".into() },
        clauses: Vec::new(),
        rajayoga_promoted: false,
    });

    // 9. Kala Sarpa Yoga (all 7 grahas strictly between Rahu -> Ketu or Ketu -> Rahu)
    let r = mod_360(rahu_lon);
    let k = mod_360(ketu_lon);
    let arc_rk = (k - r).rem_euclid(360.0);
    let arc_kr = (r - k).rem_euclid(360.0);
    let in_rk = lons.iter().all(|&l| (mod_360(l) - r).rem_euclid(360.0) <= arc_rk + 1e-6);
    let in_kr = lons.iter().all(|&l| (mod_360(l) - k).rem_euclid(360.0) <= arc_kr + 1e-6);
    let ks_status = if in_rk || in_kr { YogaStatus::StrictlySatisfied } else { YogaStatus::NotSatisfied };
    yogas.push(YogaEvaluation {
        id: "kala_sarpa".into(),
        name: "Kala Sarpa Yoga".into(),
        category: "Nodal Axis".into(),
        status: ks_status,
        classical_citation: "Modern Jyotish Compendia".into(),
        participants: vec!["Rahu".into(), "Ketu".into()],
        rationale: if in_rk || in_kr { "All 7 classical grahas bounded along one half of Rahu-Ketu axis".into() } else { "Grahas span both sides of Rahu-Ketu axis".into() },
        clauses: Vec::new(),
        rajayoga_promoted: false,
    });

    let active_count = yogas
        .iter()
        .filter(|y| matches!(y.status, YogaStatus::StrictlySatisfied | YogaStatus::PartiallySatisfied | YogaStatus::Modified))
        .count();

    YogasReport {
        jd_ut,
        asc_sign,
        yogas,
        active_count,
    }
}

pub fn evaluate_yogas_from_analysis(analysis: &FullChartAnalysis) -> Result<YogasReport, String> {
    if !analysis.asc.is_finite() || analysis.cusps.len() < 2 {
        return Err("Ascendant/Lagna required for Yoga evaluation".to_string());
    }
    let asc_sign = sign_of(analysis.asc);
    let mut lons = [0.0f64; 7];
    let mut retro = [false; 7];
    for g in Graha::ALL {
        let p = analysis
            .planets
            .iter()
            .find(|b| b.id == g.body_id())
            .ok_or_else(|| format!("Missing {} for Yogas", g.name()))?;
        lons[g.idx()] = mod_360(p.lon);
        retro[g.idx()] = p.is_retrograde;
    }
    let rahu_opt = analysis
        .planets
        .iter()
        .find(|b| {
            b.id == SE_TRUE_NODE as i32
                || b.id == SE_MEAN_NODE as i32
                || matches!(
                    b.name.to_ascii_lowercase().as_str(),
                    "rahu" | "north node" | "true node" | "mean node"
                )
        })
        .map(|p| mod_360(p.lon));
    let mut rep = evaluate_yogas_raw(
        analysis.jd_ut,
        asc_sign,
        &lons,
        rahu_opt.unwrap_or(0.0),
        rahu_opt.map(|r| mod_360(r + 180.0)).unwrap_or(180.0),
        &retro,
    );
    if rahu_opt.is_none() {
        if let Some(ks) = rep.yogas.iter_mut().find(|y| y.id == "kala_sarpa") {
            ks.status = YogaStatus::NotSatisfied;
            ks.rationale = "Nodes absent — Kala Sarpa indeterminate".to_string();
        }
        rep.active_count = rep
            .yogas
            .iter()
            .filter(|y| matches!(y.status, YogaStatus::StrictlySatisfied | YogaStatus::PartiallySatisfied | YogaStatus::Modified))
            .count();
    }
    Ok(rep)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tv2_yogas_ruchaka_shasha_neecha_bhanga_and_budhaditya_match_golden() {
        // TV2: Asc=21°Ar(0), Su=190°, Mo=44°, Ma=298°, Me=185°, Ju=275°, Ve=219°, Sa=200°
        let lons = [190.0, 44.0, 298.0, 185.0, 275.0, 219.0, 200.0];
        let retro = [false; 7];
        let rep = evaluate_yogas_raw(2451545.5, 0, &lons, 0.0, 180.0, &retro);
        let find = |id: &str| rep.yogas.iter().find(|y| y.id == id).unwrap();
        assert_eq!(find("ruchaka").status, YogaStatus::StrictlySatisfied);
        assert_eq!(find("shasha").status, YogaStatus::StrictlySatisfied);
        let nb_jup = find("neecha_bhanga_jupiter");
        assert_eq!(nb_jup.status, YogaStatus::StrictlySatisfied);
        assert!(nb_jup.clauses.len() >= 2);
        assert!(nb_jup.rajayoga_promoted);
        assert_eq!(find("budhaditya").status, YogaStatus::Modified);
    }

    #[test]
    fn moon_side_adhi_amala_and_kamala_yogas() {
        let retro = [false; 7];
        let eval = |lons: [f64; 7]| evaluate_yogas_raw(2451545.5, 0, &lons, 0.0, 180.0, &retro);
        let find = |rep: &YogasReport, id: &str| {
            rep.yogas.iter().find(|y| y.id == id).unwrap().status
        };

        // Moon 44° Taurus; Mercury 70° Gemini is 2nd from the Moon, 12th empty.
        let sunapha = eval([190.0, 44.0, 298.0, 70.0, 275.0, 219.0, 200.0]);
        assert_eq!(find(&sunapha, "sunapha"), YogaStatus::StrictlySatisfied);
        assert_eq!(find(&sunapha, "anapha"), YogaStatus::NotSatisfied);
        assert_eq!(find(&sunapha, "durudhara"), YogaStatus::NotSatisfied);

        // Venus 10° Aries joins the 12th, so only Durudhara is formed.
        let durudhara = eval([190.0, 44.0, 298.0, 70.0, 275.0, 10.0, 200.0]);
        assert_eq!(find(&durudhara, "sunapha"), YogaStatus::NotSatisfied);
        assert_eq!(find(&durudhara, "anapha"), YogaStatus::NotSatisfied);
        assert_eq!(find(&durudhara, "durudhara"), YogaStatus::StrictlySatisfied);

        // All three benefics in the 6th–8th from the Moon: Mercury 185,
        // Venus 219, Jupiter 245.
        let adhi = eval([190.0, 44.0, 298.0, 185.0, 245.0, 219.0, 200.0]);
        assert_eq!(find(&adhi, "adhi"), YogaStatus::StrictlySatisfied);
        assert!(adhi
            .yogas
            .iter()
            .find(|y| y.id == "adhi")
            .unwrap()
            .rajayoga_promoted);

        // Jupiter 275° Capricorn is the 10th from an Aries Lagna: Amala.
        let amala = eval([190.0, 44.0, 298.0, 185.0, 275.0, 219.0, 200.0]);
        assert_eq!(find(&amala, "amala"), YogaStatus::StrictlySatisfied);

        // Every graha in a kendra from Aries: Kamala / Abja.
        let kamala = eval([190.0, 100.0, 290.0, 185.0, 275.0, 200.0, 200.0]);
        assert_eq!(find(&kamala, "kamala"), YogaStatus::StrictlySatisfied);
    }

    #[test]
    fn batch_d_yogas_vipareeta_kala_sarpa_and_node_lookup_regression() {
        // Asc=Aries(0) -> H6=Virgo(Mercury), H8=Scorpio(Mars), H12=Pisces(Jupiter).
        // Put Mercury in H6 (Virgo=160°), Mars in H6 (not H8 -> 165°), Jupiter in H12 (345°).
        let lons = [190.0, 44.0, 165.0, 160.0, 345.0, 219.0, 100.0];
        let retro = [false; 7];
        let rep = evaluate_yogas_raw(2451545.5, 0, &lons, 0.0, 180.0, &retro);
        let find = |id: &str| rep.yogas.iter().find(|y| y.id == id).unwrap();
        assert_eq!(find("harsha").status, YogaStatus::StrictlySatisfied);
        assert_eq!(find("sarala").status, YogaStatus::NotSatisfied);
        assert_eq!(find("vimala").status, YogaStatus::StrictlySatisfied);

        // Kala Sarpa in_kr with planet conjunct Ketu (Rahu=100°, Ketu=280°, planet on 280°..100° arc)
        let lons_kr = [300.0, 320.0, 350.0, 280.0, 10.0, 40.0, 90.0];
        let rep_ks = evaluate_yogas_raw(2451545.5, 0, &lons_kr, 100.0, 280.0, &retro);
        assert_eq!(
            rep_ks.yogas.iter().find(|y| y.id == "kala_sarpa").unwrap().status,
            YogaStatus::StrictlySatisfied
        );
    }
}
