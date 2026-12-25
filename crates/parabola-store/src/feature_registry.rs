//! Canonical Multilingual Feature Catalog, Universal Search, & Dashboard Pin Evaluator.
//! Shared single source of truth across Flutter GUI and CLI (`parabola find`).

use serde::{Deserialize, Serialize};

use crate::cases::list_cases;
use crate::knowledge::list_knowledge_articles;
use crate::temporal_vault::list_temporal_queries;
use crate::ui_theme::PinnedFeatureRef;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FeatureCatalogEntry {
    pub id: String,
    pub title: String,
    pub category: String, // "observatory_page" | "specific_varga" | "dasha_or_timing_widget" | "strength_metric" | "special_point_or_overlay" | "saved_temporal_query" | "knowledgebase_article"
    pub tradition: String, // "jyotish" | "tropical" | "both"
    pub min_exposure: String, // "standard" | "advanced" | "research"
    pub subtitle: String,
    pub aliases: Vec<String>,
    pub kb_slug: Option<String>,
    pub route_payload: Option<String>,
}

const fn entry(
    id: &'static str,
    title: &'static str,
    category: &'static str,
    tradition: &'static str,
    min_exposure: &'static str,
    subtitle: &'static str,
    aliases: &'static [&'static str],
    kb_slug: Option<&'static str>,
) -> (
    &'static str,
    &'static str,
    &'static str,
    &'static str,
    &'static str,
    &'static str,
    &'static [&'static str],
    Option<&'static str>,
) {
    (
        id,
        title,
        category,
        tradition,
        min_exposure,
        subtitle,
        aliases,
        kb_slug,
    )
}

#[allow(clippy::type_complexity)]
const RAW_CATALOG: &[(&str, &str, &str, &str, &str, &str, &[&str], Option<&str>)] = &[
    entry(
        "observatory_overview",
        "Observatory Overview",
        "observatory_page",
        "both",
        "standard",
        "Unified Natal, Sect/Lagna, & Active Timing Brief",
        &["overview", "summary", "lagnesha", "sect"],
        None,
    ),
    entry(
        "varga_explorer",
        "Varga Explorer (D1–D150)",
        "observatory_page",
        "jyotish",
        "advanced",
        "Shodashavarga D1–D60, D81, D108 & D150 Nadiamsa + ±Δt Sensitivity",
        &[
            "varga",
            "divisional",
            "shodashavarga",
            "navamsa",
            "dashamsa",
            "d60",
            "d81",
            "d108",
            "d150",
            "nadiamsa",
        ],
        Some("kb://traditions/shodashavarga"),
    ),
    entry(
        "varga_d9",
        "Navamsha (D-9)",
        "specific_varga",
        "jyotish",
        "standard",
        "9th harmonic Rashi marriage/dharma & Vargottama matrix",
        &["d9", "navamsa", "navamsha", "vargottama"],
        Some("kb://traditions/shodashavarga"),
    ),
    entry(
        "varga_d150",
        "Nadiamsa (D-150)",
        "specific_varga",
        "jyotish",
        "research",
        "Equal 0°12' & Unequal 150-cell Shodashavarga Nadiamsa + clock sensitivity",
        &["d150", "nadiamsa", "deva keralam", "chandra kala nadi"],
        Some("kb://traditions/d150-nadiamsa"),
    ),
    entry(
        "shadbala",
        "Planetary Strength (Shadbala & Avasthas)",
        "strength_metric",
        "jyotish",
        "advanced",
        "6-Fold Shadbala Virupas, Bhava Bala, Vimsopaka, Ishta/Kashta & 4 Avasthas",
        &[
            "shadbala",
            "virupa",
            "bhava bala",
            "vimsopaka",
            "avastha",
            "baladi",
            "ishta",
            "kashta",
        ],
        Some("kb://traditions/shadbala-and-avasthas"),
    ),
    entry(
        "ashtakavarga",
        "Ashtakavarga & Kakshyas",
        "observatory_page",
        "jyotish",
        "advanced",
        "7-BAV, SAV (337), Trikona/Ekadhipatya Shodhana, Shodhya Pinda & 3°45' Kakshyas",
        &[
            "ashtakavarga",
            "bav",
            "sav",
            "bindu",
            "rekha",
            "kakshya",
            "shodhana",
            "shodhya pinda",
        ],
        Some("kb://traditions/ashtakavarga"),
    ),
    entry(
        "dasha_explorer",
        "Dasha Explorer (Vimshottari L1–L5)",
        "dasha_or_timing_widget",
        "jyotish",
        "standard",
        "Exact u128 Vimshottari L1–L5, Yogini, Ashtottari, Dwisaptati, Shattrimshat & Kalachakra",
        &[
            "dasha",
            "vimshottari",
            "yogini",
            "ashtottari",
            "dwisaptati",
            "shattrimshat",
            "kalachakra",
            "mahadasha",
            "prana",
        ],
        Some("kb://traditions/dasha-systems"),
    ),
    entry(
        "jaimini",
        "Jaimini Sutras Observatory",
        "observatory_page",
        "jyotish",
        "advanced",
        "7/8 Chara Karakas, Karakamsa/Svamsa, AL/UL/A2–12, Rashi Drishti, Argala & Chara/Narayana Dashas",
        &[
            "jaimini",
            "atmakaraka",
            "karakamsa",
            "arudha",
            "upapada",
            "argala",
            "rashi drishti",
            "chara dasha",
            "narayana",
        ],
        Some("kb://traditions/jaimini-sutras"),
    ),
    entry(
        "nakshatra_explorer",
        "Nakshatra & Compatibility Explorer",
        "observatory_page",
        "jyotish",
        "standard",
        "27 Lunar Mansions + Intercalary Abhijit, Navatara, Tara/Chandra Bala, Gandanta junctions & 36-pt Ashtakoota",
        &[
            "nakshatra",
            "abhijit",
            "tara bala",
            "chandra bala",
            "vedha",
            "ashtakoota",
            "koota",
            "gandanta",
            "ganda moola",
            "abhukta mula",
        ],
        Some("kb://traditions/nakshatras-lunar-mansions"),
    ),
    entry(
        "sudarshana_chakra",
        "Sudarshana Chakra (Three-Frame Overlay)",
        "special_point_or_overlay",
        "jyotish",
        "advanced",
        "Lagna, Chandra and Surya reference frames of the same grahas, marking consistently strong or dusthana placements",
        &[
            "sudarshana",
            "sudarshana chakra",
            "chandra chakra",
            "surya chakra",
            "three frame",
        ],
        Some("kb://traditions/nakshatras-lunar-mansions"),
    ),
    entry(
        "yogas_explorer",
        "Classical Yogas & Neecha Bhanga",
        "observatory_page",
        "jyotish",
        "advanced",
        "5-State Strength Qualification: Pancha Mahapurusha, Neecha Bhanga, Rajayogas, Sunapha/Anapha/Durudhara, Adhi, Amala, Kamala & Arishtas",
        &[
            "yoga",
            "ruchaka",
            "shasha",
            "gajakesari",
            "neecha bhanga",
            "rajayoga",
            "vipareeta",
            "kala sarpa",
            "sunapha",
            "anapha",
            "durudhara",
            "adhi yoga",
            "amala",
            "kamala",
            "abja",
        ],
        Some("kb://traditions/shadbala-and-avasthas"),
    ),
    entry(
        "panchanga",
        "Daily Panchanga (5 Limbs)",
        "observatory_page",
        "jyotish",
        "standard",
        "Tithi, Vara, Nakshatra, Yoga, Karana, Rahu/Yamaganda/Gulika Kalam, Choghadiya & Hora",
        &[
            "panchanga",
            "tithi",
            "vara",
            "karana",
            "rahu kalam",
            "choghadiya",
            "hora",
            "panchaka",
        ],
        Some("kb://traditions/panchanga-muhurta"),
    ),
    entry(
        "muhurta",
        "Electional Muhurta Finder",
        "observatory_page",
        "jyotish",
        "advanced",
        "7-Activity Muhurta Filter: Travel, Marriage, House Entry, Business, Learning & Medical",
        &[
            "muhurta",
            "abhijit muhurta",
            "election",
            "griha pravesha",
            "vivaha",
        ],
        Some("kb://traditions/panchanga-muhurta"),
    ),
    entry(
        "varshaphala_kp",
        "Varshaphala (Tajika) & KP 249 Sub-Lords",
        "observatory_page",
        "jyotish",
        "research",
        "Annual Solar Return, Muntha, Varshesha, 36 Sahams, Mudda/Patyayini & KP 249/2193 Prashna",
        &[
            "tajika",
            "varshaphala",
            "muntha",
            "varshesha",
            "saham",
            "mudda",
            "kp",
            "krishnamurti",
            "sub lord",
            "prashna",
        ],
        Some("kb://traditions/varshaphala-tajika"),
    ),
    entry(
        "tropical_dignities",
        "Tropical Essential Dignities & Reception",
        "strength_metric",
        "tropical",
        "advanced",
        "Egyptian, Lilly & Critical Greek Bounds, Dorothean/Ptolemaic Triplicity, Sect/Hayz & Dispositor Graph",
        &[
            "dignity",
            "bounds",
            "terms",
            "egyptian bounds",
            "lilly",
            "triplicity",
            "sect",
            "hayz",
            "reception",
            "peregrine",
        ],
        Some("kb://traditions/hellenistic-and-medieval-methods"),
    ),
    entry(
        "master_of_nativity",
        "Master of the Nativity (Almuten / Oikodespotes)",
        "strength_metric",
        "tropical",
        "advanced",
        "Ibn Ezra Almuten Figuris (5 Hylegical Places), Porphyry Oikodespotes & Kurios Checklist",
        &[
            "master",
            "almuten",
            "almuten figuris",
            "oikodespotes",
            "kurios",
            "ibn ezra",
            "predominator",
        ],
        Some("kb://traditions/master-of-the-nativity"),
    ),
    entry(
        "antiscia",
        "Antiscia & Contra-Antiscia Mirrors",
        "special_point_or_overlay",
        "tropical",
        "advanced",
        "Solstitial & Equinoctial Reflections, Bodily Declination OOB Check & Antiscia Transits",
        &[
            "antiscia",
            "contra antiscia",
            "solstitial mirror",
            "beholding",
            "commanding",
        ],
        Some("kb://traditions/antiscia-contra-antiscia"),
    ),
    entry(
        "zr_explorer",
        "Zodiacal Releasing (L1–L8)",
        "dasha_or_timing_widget",
        "tropical",
        "standard",
        "Exact 1/9 ns rational Fortune/Spirit/Eros ZR, Loosing of the Bond & Peak Periods",
        &[
            "zr",
            "zodiacal releasing",
            "loosing of the bond",
            "lot of fortune",
            "spirit",
        ],
        Some("kb://traditions/zodiacal-releasing"),
    ),
    entry(
        "profections_firdaria",
        "Annual Profections & Firdaria",
        "dasha_or_timing_widget",
        "tropical",
        "standard",
        "Annual/Monthly/Daily Profections, Lord of the Year & Abu Ma'shar/Bonatti Firdaria",
        &[
            "profection",
            "profections",
            "firdaria",
            "lord of the year",
            "time lord",
        ],
        Some("kb://traditions/annual-profections"),
    ),
    entry(
        "primary_directions",
        "Distributions & Primary Directions",
        "observatory_page",
        "tropical",
        "research",
        "Distributions through Egyptian Bounds & Spherical Trig Primary Directions (Polar Guard)",
        &[
            "primary directions",
            "distributions",
            "aphesis",
            "naibod",
            "oblique ascension",
        ],
        Some("kb://traditions/hellenistic-and-medieval-methods"),
    ),
    entry(
        "tropical_charts",
        "Returns, Composite, Davison, Local Space & 90° Dial",
        "observatory_page",
        "tropical",
        "research",
        "Solar/Lunar Returns (<0.1s), Addey Harmonics, ARMC Composite, Spherical Davison & Local Space Bearings",
        &[
            "solar return",
            "lunar return",
            "composite",
            "davison",
            "harmonic",
            "local space",
            "relocation",
            "progressed lunation",
            "uranian 90",
        ],
        Some("kb://traditions/uranian-midpoints-90-dial"),
    ),
    entry(
        "temporal_research_lab",
        "Temporal Research Query Lab",
        "observatory_page",
        "both",
        "research",
        "Multi-Condition Smith's-Rule Temporal Pushdown, Hermite Splines & Saved Vault Queries",
        &[
            "research lab",
            "temporal query",
            "query builder",
            "pattern",
            "hermite",
            "interval",
        ],
        None,
    ),
    entry(
        "overlay_antiscia",
        "Chart Overlay: Antiscia Mirrors",
        "special_point_or_overlay",
        "both",
        "standard",
        "Toggle Antiscion mirror points & solstitial chords directly on Chart Wheel",
        &["overlay antiscia", "antiscia chord"],
        Some("kb://traditions/antiscia-contra-antiscia"),
    ),
    entry(
        "overlay_special_lagnas",
        "Chart Overlay: Special Lagnas & Arudhas",
        "special_point_or_overlay",
        "jyotish",
        "standard",
        "Toggle Bhava/Hora/Ghati/Sree/Pranapada Lagnas, Upagrahas & Arudha Padas",
        &[
            "special lagna",
            "gulika",
            "mandi",
            "hora lagna",
            "ghati lagna",
        ],
        Some("kb://traditions/jaimini-sutras"),
    ),
    entry(
        "asteroid_explorer",
        "NASA 300-Asteroid Explorer & Aspect Scanner",
        "observatory_page",
        "both",
        "advanced",
        "300 NAIF CODES minor planets (Ceres, Pallas, Juno, Vesta, Psyche, Eros, Chiron-free ast300) with wheel promotion",
        &[
            "asteroid",
            "asteroids",
            "ceres",
            "pallas",
            "juno",
            "vesta",
            "eros",
            "psyche",
            "hygiea",
            "naif",
        ],
        None,
    ),
    entry(
        "overlay_asteroids",
        "Chart Overlay: NASA 300-Asteroid Ring",
        "special_point_or_overlay",
        "both",
        "standard",
        "Toggle curated or full NASA 300-asteroid tick ring directly on Chart Wheel",
        &["overlay asteroids", "asteroid ring"],
        None,
    ),
    entry(
        "progressions_solar_arc",
        "Secondary Progressions, Solar Arc & Planetary Returns",
        "observatory_page",
        "tropical",
        "standard",
        "Day-for-a-year Secondary Progressions, Solar Arc directions, and explicit Solar/Moon/planetary returns",
        &[
            "secondary progression",
            "progressions",
            "progressed chart",
            "progressed moon",
            "tertiary progression",
            "minor progression",
            "solar arc",
            "solar arc directions",
            "directed chart",
            "solar return",
            "lunar return",
            "planetary return",
            "jupiter return",
            "saturn return",
        ],
        Some("kb://traditions/annual-profections"),
    ),
    entry(
        "almanac",
        "Almanac: Planting by the Signs",
        "dasha_or_timing_widget",
        "tropical",
        "standard",
        "Moon sign, phase and the Man of Signs for each day, best days for garden and farm jobs, and reminders",
        &[
            "planting by the signs",
            "farmers almanac",
            "almanac",
            "man of signs",
            "moon garden",
            "gardening by the moon",
            "best days",
            "light of the moon",
            "dark of the moon",
            "foxfire",
        ],
        Some("kb://traditions/planting-by-the-signs"),
    ),
    entry(
        "zodiac_palette",
        "Zodiac Palette & Chart Colours",
        "observatory_page",
        "both",
        "standard",
        "Colours drawn from a birth chart, chart colours and line weight of your own, and an app theme made from your palette",
        &[
            "zodiac palette",
            "colour palette",
            "color palette",
            "chart colours",
            "chart colors",
            "birth chart colors",
            "theme from my chart",
            "sign colours",
            "king scale",
        ],
        None,
    ),
    entry(
        "electional_lab",
        "Electional Lab, Horary, Planetary Hours & Mundane Cycles",
        "observatory_page",
        "tropical",
        "advanced",
        "Fitness-ranked electional search with disclaimer, classical horary judgment (translation, collection, refranation, prohibition, besiegement, five-dignity reception), unequal planetary hours, decumbiture crisis days, Aries ingresses & grand conjunctions, with custom-election alerts",
        &[
            "electional",
            "election",
            "horary",
            "planetary hours",
            "decumbiture",
            "mundane",
            "aries ingress",
            "grand conjunction",
            "alert",
            "void of course",
            "translation of light",
            "collection of light",
            "refranation",
            "prohibition",
            "besiegement",
            "reception",
        ],
        Some("kb://traditions/hellenistic-and-medieval-methods"),
    ),
    entry(
        "cyclic_index",
        "Cyclic Index (Barbault)",
        "observatory_page",
        "both",
        "standard",
        "Sum of the ten Jupiter–Pluto pair angles over three centuries, with its lows, highs and the pairs at any date",
        &[
            "cyclic index",
            "indice cyclique",
            "barbault",
            "gouchon",
            "mundane",
            "outer planet cycles",
            "planetary concentration",
        ],
        Some("kb://traditions/barbault-cyclic-index"),
    ),
];

pub fn list_feature_catalog() -> Vec<FeatureCatalogEntry> {
    RAW_CATALOG
        .iter()
        .map(
            |&(id, title, cat, trad, exp, sub, aliases, kb)| FeatureCatalogEntry {
                id: id.into(),
                title: title.into(),
                category: cat.into(),
                tradition: trad.into(),
                min_exposure: exp.into(),
                subtitle: sub.into(),
                aliases: aliases.iter().map(|s| s.to_string()).collect(),
                kb_slug: kb.map(str::to_string),
                route_payload: Some(format!("observatory:{id}")),
            },
        )
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UniversalSearchHit {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub category: String,
    pub result_kind: String, // "feature" | "knowledgebase" | "case" | "saved_query"
    pub pinnable: bool,
    pub kb_slug: Option<String>,
    pub route_payload: Option<String>,
}

pub fn search_universal(
    query: &str,
    category_filter: Option<&str>,
    include_kb: bool,
    include_cases: bool,
    include_saved_queries: bool,
) -> Vec<UniversalSearchHit> {
    let ql = query.trim().to_ascii_lowercase();
    let mut hits = Vec::new();
    let cat_ok = |c: &str| {
        category_filter
            .map(|f| f.is_empty() || f.eq_ignore_ascii_case("all") || f.eq_ignore_ascii_case(c))
            .unwrap_or(true)
    };

    for f in list_feature_catalog() {
        if !cat_ok(&f.category) {
            continue;
        }
        let matched = ql.is_empty()
            || f.title.to_ascii_lowercase().contains(&ql)
            || f.subtitle.to_ascii_lowercase().contains(&ql)
            || f.id.contains(&ql)
            || f.aliases
                .iter()
                .any(|a| a.to_ascii_lowercase().contains(&ql));
        if matched {
            hits.push(UniversalSearchHit {
                id: f.id,
                title: f.title,
                subtitle: f.subtitle,
                category: f.category,
                result_kind: "feature".into(),
                pinnable: true,
                kb_slug: f.kb_slug,
                route_payload: f.route_payload,
            });
        }
    }

    if include_saved_queries && cat_ok("saved_temporal_query") {
        for sq in list_temporal_queries() {
            if ql.is_empty()
                || sq.name.to_ascii_lowercase().contains(&ql)
                || sq.id.to_ascii_lowercase().contains(&ql)
            {
                hits.push(UniversalSearchHit {
                    id: sq.id.clone(),
                    title: sq.name,
                    subtitle: format!("{} conditions saved query", sq.predicates.len()),
                    category: "saved_temporal_query".into(),
                    result_kind: "saved_query".into(),
                    pinnable: true,
                    kb_slug: None,
                    route_payload: Some(format!("query:{}", sq.id)),
                });
            }
        }
    }

    if include_cases && cat_ok("case") && !ql.is_empty() {
        for c in list_cases() {
            if c.title.to_ascii_lowercase().contains(&ql) || c.id.to_ascii_lowercase().contains(&ql)
            {
                hits.push(UniversalSearchHit {
                    id: c.id.clone(),
                    title: c.title,
                    subtitle: format!("Vault Case ({} charts)", c.chart_count),
                    category: "case".into(),
                    result_kind: "case".into(),
                    pinnable: false,
                    kb_slug: None,
                    route_payload: Some(format!("case:{}", c.id)),
                });
            }
        }
    }

    if include_kb && cat_ok("knowledgebase_article") {
        let q_opt = if ql.is_empty() {
            None
        } else {
            Some(ql.as_str())
        };
        for art in list_knowledge_articles(None, q_opt) {
            hits.push(UniversalSearchHit {
                id: art.slug.clone(),
                title: art.title,
                subtitle: art.subtitle,
                category: "knowledgebase_article".into(),
                result_kind: "knowledgebase".into(),
                pinnable: true,
                kb_slug: Some(art.slug.clone()),
                // Its own kb:// address; preset_query_key names a query, not a page.
                route_payload: Some(art.slug),
            });
            if hits.len() >= 60 {
                break;
            }
        }
    }

    hits
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PinnedFeatureEvaluation {
    pub id: String,
    pub kind: String,
    pub title: String,
    pub summary_value: String,
    pub subtitle: String,
    pub route_payload: Option<String>,
}

pub fn evaluate_pinned_features(
    pins: &[PinnedFeatureRef],
    jd_ut: f64,
    lat: f64,
    lon: f64,
    sidereal_ayanamsa: Option<i32>,
) -> Vec<PinnedFeatureEvaluation> {
    let catalog = list_feature_catalog();
    let chart_sid = crate::analysis::compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        "W",
        Some(sidereal_ayanamsa.unwrap_or(1)),
        None,
        &[],
    )
    .ok();
    let chart_trop = crate::analysis::compute_full_chart_analysis_with_sidereal(
        jd_ut,
        lat,
        lon,
        "P",
        None,
        None,
        &[],
    )
    .ok();

    pins.iter()
        .map(|pin| {
            let meta = catalog.iter().find(|c| c.id == pin.id);
            let title = pin
                .label
                .clone()
                .or_else(|| meta.map(|m| m.title.clone()))
                .unwrap_or_else(|| pin.id.clone());
            let (summary_value, subtitle) = match pin.id.as_str() {
                "varga_d9" | "varga_explorer" => chart_sid
                    .as_ref()
                    .map(|a| {
                        let s = crate::vedic::varga::compute_varga_position(
                            a.asc,
                            crate::vedic::varga::VargaDivision::D9,
                            &Default::default(),
                        );
                        (
                            format!("D9 Asc: {}", crate::zodiac::SIGN_NAMES[s.0]),
                            "Shodashavarga D1–D150 ready".into(),
                        )
                    })
                    .unwrap_or_else(|| ("D9 Ready".into(), "Open Varga Explorer".into())),
                "varga_d150" => chart_sid
                    .as_ref()
                    .map(|a| {
                        let s = crate::vedic::varga::compute_varga_position(
                            a.asc,
                            crate::vedic::varga::VargaDivision::D150,
                            &Default::default(),
                        );
                        (
                            format!("Nadiamsa #{} • {}", s.2 + 1, crate::zodiac::SIGN_NAMES[s.0]),
                            "Equal & Unequal 150 Nadiamsa".into(),
                        )
                    })
                    .unwrap_or_else(|| ("D150 Ready".into(), "Nadiamsa Research".into())),
                "dasha_explorer" => chart_sid
                    .as_ref()
                    .and_then(|a| a.dasha_summary.as_ref())
                    .map(|d| {
                        (
                            d.active.summary_line.clone(),
                            format!("Janma {} P{}", d.nakshatra_name, d.nakshatra_pada),
                        )
                    })
                    .unwrap_or_else(|| {
                        (
                            "Vimshottari L1–L5".into(),
                            "Tap to open Dasha Explorer".into(),
                        )
                    }),
                "ashtakavarga" => chart_sid
                    .as_ref()
                    .and_then(|a| {
                        crate::vedic::ashtakavarga::compute_ashtakavarga_from_analysis(
                            a,
                            &Default::default(),
                        )
                        .ok()
                    })
                    .map(|av| {
                        (
                            format!(
                                "SAV = {} • Lagna {}",
                                av.sav_total,
                                crate::zodiac::SIGN_NAMES[av.asc_sign]
                            ),
                            "BAV/SAV + Shodhya Pinda".into(),
                        )
                    })
                    .unwrap_or_else(|| ("SAV 337".into(), "Open Ashtakavarga".into())),
                "antiscia" => chart_trop
                    .as_ref()
                    .map(|a| {
                        let rep = crate::tropical::antiscia::compute_antiscia_report(
                            a,
                            Default::default(),
                            None,
                        );
                        (
                            format!("{} antiscia mirrors", rep.contacts.len()),
                            "Solstitial / Equinoctial Reflections".into(),
                        )
                    })
                    .unwrap_or_else(|| ("Antiscia".into(), "Solstice Reflections".into())),
                "master_of_nativity" => chart_trop
                    .as_ref()
                    .and_then(|a| {
                        let allow_modern = crate::ui_theme::get_ui_preferences()
                            .default_chart_settings
                            .allow_modern_master_of_nativity;
                        crate::tropical::master::evaluate_master_of_nativity(
                            a,
                            &crate::tropical::master::MasterOfNativityConfig {
                                allow_modern_planets: allow_modern,
                                ..Default::default()
                            },
                        )
                        .ok()
                    })
                    .map(|m| {
                        (
                            m.headline_badge,
                            format!("Chart Ruler: {}", m.chart_ruler.name()),
                        )
                    })
                    .unwrap_or_else(|| {
                        ("Almuten / Oikodespotes".into(), "Master of Nativity".into())
                    }),
                "panchanga" => {
                    crate::panchanga::compute_panchanga_report(jd_ut, lat, lon, &Default::default())
                        .map(|p| {
                            (
                                format!("{} • {}", p.tithi_name, p.nakshatra_name),
                                format!("{} | Hora {}", p.vara_name, p.hora_lord),
                            )
                        })
                        .unwrap_or_else(|_| ("Daily Panchanga".into(), "5 Limbs & Muhurta".into()))
                }
                "sudarshana_chakra" => chart_sid
                    .as_ref()
                    .map(|a| {
                        let mut lons = [f64::NAN; 7];
                        for g in crate::vedic::Graha::ALL {
                            if let Some(p) = a.planets.iter().find(|p| p.id == g.body_id()) {
                                lons[g.idx()] = p.lon;
                            }
                        }
                        let rep = crate::vedic::sudarshana::compute_sudarshana(&lons, a.asc, None);
                        (
                            format!(
                                "Lagna {} • Moon {} • Sun {}",
                                rep.lagna_sign, rep.chandra_sign, rep.surya_sign
                            ),
                            "Three-frame Sudarshana overlay".into(),
                        )
                    })
                    .unwrap_or_else(|| ("Sudarshana Chakra".into(), "Three-frame overlay".into())),
                _ => (
                    meta.map(|m| m.title.clone())
                        .unwrap_or_else(|| pin.id.clone()),
                    meta.map(|m| m.subtitle.clone()).unwrap_or_default(),
                ),
            };
            PinnedFeatureEvaluation {
                id: pin.id.clone(),
                kind: pin.kind.clone(),
                title,
                summary_value,
                subtitle,
                route_payload: meta.and_then(|m| m.route_payload.clone()),
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn knowledge_hits_route_to_their_own_article() {
        let hits = search_universal("moon", Some("knowledgebase_article"), true, false, false);
        assert!(!hits.is_empty());
        for h in hits {
            assert!(h.route_payload.as_deref().is_some_and(|r| r.starts_with("kb://")), "{h:?}");
        }
    }
}
