//! Compiled cross-layer PARABOLA Knowledgebase (`kb://...` & `parabola://v1/knowledge/...`)
//! and Public-Domain Classical Literature Library Reader.
//!
//! Grounds PARABOLA's reference encyclopedia in NASA / JPL / IAU physical data and
//! Full-HD (`1920x1080`) NASA public-domain imagery across celestial bodies, astronomical
//! concepts (Galactic Center, Syzygies, Perigee/Apogee & Apsides, Retrograde Loops,
//! Planetary Phases & Seasons, Precession, Fixed-Star Proper Motion, and Declination OOB),
//! lunar octants, synodic cycles, and searchable public-domain primary historical texts.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};

use chrono::Utc;
use flate2::Compression;
use flate2::read::{DeflateDecoder, GzDecoder};
use flate2::write::ZlibEncoder;
use serde::{Deserialize, Serialize};

pub(crate) use crate::knowledge_model::bf;
pub use crate::knowledge_model::{
    KbAmbiguity, KbExpansion, KbMeaning, KnowledgeArticle, ScienceFact, TraditionFactoid,
};
use crate::ui_theme::resolve_vault_root_dir;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TraditionLensInfo {
    pub id: String,
    pub label: String,
    pub symbol: String,
    pub description: String,
    pub is_builtin: bool,
    pub article_count: usize,
    pub factoid_count: usize,
    /// "astrological", or "adjacent" for a neighbouring system (Human Design, tarot, …)
    /// that the user switches on and that is labelled as separate from astrology.
    #[serde(default = "default_lens_kind")]
    pub kind: String,
}

fn default_lens_kind() -> String {
    "astrological".to_string()
}

/// A neighbouring system that plugs into the knowledge base as an optional lens:
/// hidden articles under its own slug prefix, plus factoids it adds to built-in
/// articles. Off until the user turns on the experiment with the same id. New
/// systems (numerology, …) join by adding a module and a row here, a lens row in
/// `BUILTIN_TRADITION_LENSES`, and the id in `ui_theme::HIDDEN_EXPERIMENTS`.
pub struct AdjacentSystem {
    pub id: &'static str,
    pub slug_prefix: &'static str,
    pub articles: fn() -> &'static [KnowledgeArticle],
    pub factoids_for: fn(&str) -> Vec<TraditionFactoid>,
}

pub const ADJACENT_SYSTEMS: &[AdjacentSystem] = &[
    AdjacentSystem {
        id: crate::knowledge_human_design::EXPERIMENT_ID,
        slug_prefix: crate::knowledge_human_design::SLUG_PREFIX,
        articles: crate::knowledge_human_design::articles,
        factoids_for: |_| Vec::new(),
    },
    AdjacentSystem {
        id: crate::knowledge_tarot::EXPERIMENT_ID,
        slug_prefix: crate::knowledge_tarot::SLUG_PREFIX,
        articles: crate::knowledge_tarot::articles,
        factoids_for: crate::knowledge_tarot::factoids_for,
    },
    AdjacentSystem {
        id: crate::numerology::EXPERIMENT_ID,
        slug_prefix: crate::numerology::SLUG_PREFIX,
        articles: crate::numerology::articles,
        factoids_for: crate::numerology::factoids_for,
    },
];

fn adjacent_system(id: &str) -> Option<&'static AdjacentSystem> {
    ADJACENT_SYSTEMS.iter().find(|a| a.id == id)
}

fn unlocked_adjacent_systems(vault_root: &Path) -> Vec<&'static AdjacentSystem> {
    ADJACENT_SYSTEMS
        .iter()
        .filter(|a| crate::ui_theme::is_experiment_unlocked_in_root(vault_root, a.id))
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct KnowledgeFactoidInput {
    #[serde(default)]
    pub id: Option<String>,
    pub tradition: String,
    #[serde(default)]
    pub term: String,
    pub text: String,
    #[serde(default)]
    pub tags: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct UserKnowledgeArticleInput {
    #[serde(default)]
    pub slug: Option<String>,
    pub title: String,
    #[serde(default)]
    pub subtitle: String,
    #[serde(default)]
    pub symbol: String,
    #[serde(default)]
    pub category: String,
    pub body: String,
    #[serde(default)]
    pub notes: String,
    #[serde(default)]
    pub traditions: Vec<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub related_slugs: Vec<String>,
    #[serde(default)]
    pub factoids: Vec<KnowledgeFactoidInput>,
}

pub(crate) fn kb_expansions() -> &'static HashMap<String, KbExpansion> {
    static MAP: OnceLock<HashMap<String, KbExpansion>> = OnceLock::new();
    MAP.get_or_init(|| {
        serde_json::from_str(include_str!("../../../assets/knowledge/kb_expansions.json"))
            .expect("assets/knowledge/kb_expansions.json is valid")
    })
}

/// Attaches the hand-curated expansion (disambiguation, in-depth notes and
/// tradition-specific ambiguities) to any article, including the procedurally
/// generated zodiac articles that do not go through `to_article`.
pub(crate) fn kb_expansion_for(slug: &str) -> Option<KbExpansion> {
    if let Some(id) = slug.strip_prefix("kb://stars/") {
        return crate::knowledge_stars::expansion_for(id);
    }
    kb_expansions().get(slug).cloned()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KnowledgeLink {
    pub slug: String,
    pub title: String,
    pub subtitle: String,
    pub category: String,
    pub symbol: String,
    pub deep_link_uri: String,
    #[serde(default)]
    pub traditions: Vec<String>,
}

impl KnowledgeArticle {
    pub fn to_link(&self) -> KnowledgeLink {
        KnowledgeLink {
            slug: self.slug.clone(),
            title: self.title.clone(),
            subtitle: self.subtitle.clone(),
            category: self.category.clone(),
            symbol: self.symbol.clone(),
            deep_link_uri: self.deep_link_uri.clone(),
            traditions: self.traditions.clone(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PublicDomainBookMeta {
    pub id: String,
    pub title: String,
    pub author: String,
    pub era: String,
    pub original_year: String,
    pub edition_note: String,
    pub license: String,
    pub source_url: String,
    pub asset_file: String,
    pub bundled_locally: bool,
    pub tradition: String,
    pub traditions: Vec<String>,
    pub summary: String,
    pub approx_chars: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LibraryBookExport {
    pub book: PublicDomainBookMeta,
    pub format: String,
    pub mime_type: String,
    pub path: String,
    pub size_bytes: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LibrarySearchHit {
    pub offset_chars: usize,
    pub snippet: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LibraryBookExcerpt {
    pub book: PublicDomainBookMeta,
    pub offset_chars: usize,
    pub returned_chars: usize,
    pub total_chars: usize,
    pub text: String,
    pub matches: Vec<LibrarySearchHit>,
    pub available: bool,
}

pub const MAX_YEAR_OF_LIFE_AGE: u32 = 120;

fn strip_kb_prefix(s: &str) -> &str {
    s.strip_prefix("parabola://v1/knowledge/")
        .or_else(|| s.strip_prefix("parabola://knowledge/"))
        .or_else(|| s.strip_prefix("kb://"))
        .unwrap_or(s)
        .trim_matches('/')
}

/// Extracts an age in `0..=MAX_YEAR_OF_LIFE_AGE` from canonical or alias year slugs.
pub fn parse_year_of_life_age(raw: &str) -> Option<u32> {
    let trimmed = raw
        .trim()
        .split('?')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    let stripped = strip_kb_prefix(&trimmed);

    let num_str = stripped
        .strip_prefix("years/age-")
        .or_else(|| stripped.strip_prefix("years/"))
        .or_else(|| stripped.strip_prefix("age/"))
        .or_else(|| stripped.strip_prefix("profection/"))
        .or_else(|| stripped.strip_prefix("age-"))?;

    if num_str.is_empty() || !num_str.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let age = num_str.parse::<u32>().ok()?;
    (age <= MAX_YEAR_OF_LIFE_AGE).then_some(age)
}

pub fn is_builtin_year_of_life_slug(raw: &str) -> bool {
    parse_year_of_life_age(raw).is_some()
}

/// Extracts a 1-based Sabian Symbol index (`1..=360`) from explicit `sabian/` or `sabian-` slugs/URIs.
pub fn parse_sabian_slug_index(raw: &str) -> Option<u16> {
    let lower = raw
        .trim()
        .split('?')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    let stripped = strip_kb_prefix(&lower);
    let rest = stripped
        .strip_prefix("sabian/")
        .or_else(|| stripped.strip_prefix("sabian-"))?;
    crate::sabian::parse_sabian_ref(rest)
}

pub fn make_knowledge_deep_link(slug: &str) -> String {
    let trimmed = normalize_knowledge_slug(slug);
    let path = trimmed.strip_prefix("kb://").unwrap_or(&trimmed);
    format!("parabola://v1/knowledge/{path}")
}

/// Normalizes `"parabola://v1/knowledge/transits/saturn-return?foo=1"`,
/// `"kb://planetarium/bodies/jupiter"`, `"kb://transits/saturn-return"`,
/// `"kb://age/29"`, `"kb://sabian/135"`, or `"transits/saturn-return"` into a canonical article slug.
pub fn normalize_knowledge_slug(raw: &str) -> String {
    let s = raw.trim().split('?').next().unwrap_or("").trim();
    if let Some(age) = parse_year_of_life_age(s) {
        return format!("kb://years/age-{age}");
    }
    if let Some(sab_idx) = parse_sabian_slug_index(s)
        && let Some(sym) = crate::sabian::sabian_by_index(sab_idx)
    {
        return sym.slug;
    }
    if let Some(z_slug) = crate::knowledge_zodiac::canonical_zodiac_slug_if_match(s) {
        return z_slug;
    }
    let stripped = strip_kb_prefix(s);

    if let Some(body) = stripped.strip_prefix("planetarium/bodies/") {
        return format!("kb://bodies/{body}");
    }
    if let Some(id) = stripped.strip_prefix("planetarium/stars/") {
        let id = id.trim_end_matches('/').to_ascii_lowercase();
        if crate::knowledge_stars::is_star_id(&id) {
            return format!("kb://stars/{id}");
        }
    }
    if stripped.starts_with("planetarium/stars/") {
        return "kb://astronomy/fixed-stars-and-proper-motion".to_string();
    }
    match stripped {
        "vedic/panchanga" | "vedic/rahu-kaal" | "vedic/muhurta" | "timing/planetary-hours" => {
            return "kb://traditions/panchanga-muhurta".to_string();
        }
        "vedic/vimshottari-dasha" => return "kb://traditions/vimshottari-dasha".to_string(),
        "vedic/nakshatras" | "vedic/tara-bala" => {
            return "kb://traditions/nakshatras-lunar-mansions".to_string();
        }
        "vedic/gochar" => return "kb://traditions/vedic-square-charts".to_string(),
        "vedic/ayanamsa" | "foundations/zodiac-systems" => {
            return "kb://traditions/ayanamsa-sidereal-zodiac".to_string();
        }
        "timing/zodiacal-releasing" | "lots/part-of-fortune" => {
            return "kb://traditions/zodiacal-releasing".to_string();
        }
        "timing/profections" => return "kb://traditions/annual-profections".to_string(),
        "timing/firdaria" => return "kb://traditions/firdaria-time-lords".to_string(),
        "timing/transits" => return "kb://cycles/pattern-resonance".to_string(),
        "motions/retrograde-planets" => {
            return "kb://astronomy/retrograde-and-synodic-cycles".to_string();
        }
        "motions/lunar-phases" => return "kb://astronomy/syzygy".to_string(),
        "motions/eclipses" => return "kb://lunations/eclipses".to_string(),
        "foundations/intro" => {
            return "kb://astronomy/equinoxes-solstices-precession".to_string();
        }
        "charts/the-big-three" | "houses/angles" => return "kb://houses/1".to_string(),
        _ => {}
    }
    format!("kb://{stripped}")
}

#[derive(Clone, Copy)]
struct FactPair(&'static str, &'static str);

struct ArticleDef {
    slug: &'static str,
    category: &'static str,
    title: &'static str,
    subtitle: &'static str,
    symbol: &'static str,
    astronomy: &'static str,
    astrology: &'static str,
    preparation_notes: &'static str,
    keywords: &'static [&'static str],
    related_slugs: &'static [&'static str],
    preset_query_key: Option<&'static str>,
    image_asset: Option<&'static str>,
    nasa_id: Option<&'static str>,
    nasa_credit: Option<&'static str>,
    nasa_url: Option<&'static str>,
    science_facts: &'static [FactPair],
    sources: &'static [&'static str],
}

const ARTICLES: &[ArticleDef] = &[
    // ── NASA / IAU CELESTIAL BODIES ──────────────────────────────────────────
    ArticleDef {
        slug: "kb://bodies/sun",
        category: "bodies",
        title: "Sun (Sol • G2V Main-Sequence Star)",
        subtitle: "99.86% of Solar System mass • Solar System barycentric anchor",
        symbol: "☉",
        astronomy: "A population-I G2V yellow dwarf star fusing ~600 million tonnes of hydrogen into helium every second inside a ~15 million K core. Earth's 23.439° axial obliquity makes the Sun's apparent ecliptic position sweep symmetrically between declinations −23.44° and +23.44° over one 365.2422-day tropical year, defining terrestrial seasons (L_s).",
        astrology: "Traditional chart anchor defining solar illumination, planetary elongation, sect (diurnal above horizon / nocturnal below), and cazimi/combustion solar proximity bands tracked live in PARABOLA via swe_pheno_ut.",
        preparation_notes: "Never view directly without ISO 12312-2 solar filtration. Earth reaches perihelion (~0.983 AU) in early January and aphelion (~1.017 AU) in early July.",
        keywords: &["Sun", "Sol", "SDO", "1 AU", "Solar Cycle", "Earth Seasons"],
        related_slugs: &[
            "kb://bodies/earth",
            "kb://astronomy/equinoxes-solstices-precession",
            "kb://astronomy/syzygy",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/sun.jpg"),
        nasa_id: Some("PIA17669"),
        nasa_credit: Some("NASA / Solar Dynamics Observatory (SDO) / AIA"),
        nasa_url: Some("https://science.nasa.gov/sun/"),
        science_facts: &[
            FactPair("Mean Radius", "696,340 km (109 × Earth)"),
            FactPair("Mass Share", "1.9885 × 10³⁰ kg (99.86%)"),
            FactPair("1 AU Light Time", "8 min 19.0 s (149,597,871 km)"),
            FactPair("Photosphere", "5,772 K (~5,500 °C)"),
            FactPair("Visual Magnitude", "−26.74 mag"),
            FactPair("Galactic Orbit", "~225–250 Myr"),
        ],
        sources: &[
            "NASA Sun Science — https://science.nasa.gov/sun/",
            "NASA NSSDCA Sun Fact Sheet",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/moon",
        category: "bodies",
        title: "Moon (Luna • Earth's Natural Satellite)",
        subtitle: "Tidally locked rocky world • 29.53-day synodic cycle & tidal driver",
        symbol: "☽",
        astronomy: "Formed ~4.5 billion years ago likely via a giant Mars-sized impact (Theia) with proto-Earth. Its orbit averages 384,400 km away, tilted 5.145° to the ecliptic with eccentricity 0.0549—producing regular perigee (~356,500–363,300 km) and apogee (~405,500–406,700 km) distance extremes plus ~18.613-year Major/Minor Lunar Standstills.",
        astrology: "Moves ~13.2° per day across all 12 signs in 27.32 days (sidereal) and completes its eight observational phase octants in 29.53 days (synodic). Eclipses occur strictly when New or Full Moon syzygies fall close to its orbital nodes.",
        preparation_notes: "PARABOLA computes live Moon perigee/apogee distance percentages, horizontal parallax (~0.90°–1.02°), and terminator illumination directly from Laminar One.",
        keywords: &[
            "Moon",
            "Luna",
            "LRO",
            "Perigee",
            "Apogee",
            "Lunar Standstill",
        ],
        related_slugs: &[
            "kb://astronomy/perigee-apogee-apsides",
            "kb://astronomy/syzygy",
            "kb://bodies/lunar-nodes",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / Goddard Space Flight Center / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/"),
        science_facts: &[
            FactPair("Mean Radius", "1,737.4 km (0.273 × Earth)"),
            FactPair("Mean Distance", "384,400 km (0.00257 AU)"),
            FactPair("Perigee – Apogee", "~356,500 – 406,700 km"),
            FactPair("Synodic Month", "29.53059 days"),
            FactPair("Orbital Inclination", "5.145° to Ecliptic"),
            FactPair("Apparent Diameter", "29.4' – 33.5' arcmin"),
        ],
        sources: &[
            "NASA Moon Science — https://science.nasa.gov/moon/",
            "NASA NSSDCA Moon Fact Sheet",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/mercury",
        category: "bodies",
        title: "Mercury (☿ • Innermost Rocky Planet)",
        subtitle: "3:2 spin-orbit resonance • Extreme orbital eccentricity (0.2056)",
        symbol: "☿",
        astronomy: "Mercury races around the Sun every 87.97 days at a semi-major axis of 0.3871 AU with the highest eccentricity of any major planet (0.3075 AU at perihelion to 0.4667 AU at aphelion). Locked in a 3:2 spin-orbit resonance with nearly zero axial tilt (0.034°), it experiences no seasonal shift—surface heating swings from 100 K to 700 K purely from distance and slow solar insolation.",
        astrology: "As an inferior planet always within 18°–28° of the Sun, Mercury shifts frequently between Morning Star (oriental, rising before dawn) and Evening Star (occidental, setting after dusk), executing three ~22-day retrograde loops per year.",
        preparation_notes: "Look near the horizon during greatest eastern or western elongation—rarely dark-sky overhead due to its tight solar tether.",
        keywords: &[
            "Mercury",
            "MESSENGER",
            "Elongation",
            "3:2 Resonance",
            "Perihelion",
        ],
        related_slugs: &[
            "kb://astronomy/retrograde-and-synodic-cycles",
            "kb://astronomy/planetary-phases-and-seasons",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/mercury.jpg"),
        nasa_id: Some("PIA15162"),
        nasa_credit: Some("NASA / Johns Hopkins APL / Carnegie Inst. of Washington"),
        nasa_url: Some("https://science.nasa.gov/mercury/"),
        science_facts: &[
            FactPair("Mean Radius", "2,439.7 km"),
            FactPair("Semi-Major Axis", "0.3871 AU (e = 0.2056)"),
            FactPair("Sidereal Orbit", "87.969 days"),
            FactPair("Synodic Period", "115.88 days"),
            FactPair("Axial Tilt", "0.034° (No Seasons)"),
            FactPair("Max Elongation", "18° – 28° from Sun"),
        ],
        sources: &[
            "NASA Mercury Exploration — https://science.nasa.gov/mercury/",
            "NASA MESSENGER Mission Fact Sheet",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/venus",
        category: "bodies",
        title: "Venus (♀ • Cloud-Veiled Terrestrial World)",
        subtitle: "Retrograde axial rotation • Full crescent-to-gibbous telescopic phases",
        symbol: "♀",
        astronomy: "Almost Earth's twin in size (6,051.8 km radius) and density, Venus orbits every 224.70 days at 0.7233 AU in nearly a pure circle (e = 0.0068). It rotates backward on its axis (243.02 Earth days, axial tilt 177.36°), yielding an effective tilt of only 2.64° and negligible seasons beneath a super-rotating 92-bar CO₂ atmosphere and reflective sulfuric-acid cloud deck.",
        astrology: "Galileo's 1610 observation of Venus passing through complete crescent, quarter, and gibbous phases proved heliocentric geometry. Earth and Venus trace a near-exact 8:13 orbital resonance every 8 years (~5 synodic cycles of 583.92 days).",
        preparation_notes: "Venus appears brightest (mag −4.5 to −4.8) during its ~25–35% crescent phase shortly before or after inferior conjunction due to closer proximity (~0.28 AU).",
        keywords: &[
            "Venus",
            "Magellan",
            "Morning Star",
            "Evening Star",
            "Phases",
            "Galileo",
        ],
        related_slugs: &[
            "kb://astronomy/planetary-phases-and-seasons",
            "kb://astronomy/retrograde-and-synodic-cycles",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/venus.jpg"),
        nasa_id: Some("PIA00271"),
        nasa_credit: Some("NASA / JPL-Caltech / Magellan"),
        nasa_url: Some("https://science.nasa.gov/venus/"),
        science_facts: &[
            FactPair("Mean Radius", "6,051.8 km (0.949 × Earth)"),
            FactPair("Semi-Major Axis", "0.7233 AU (e = 0.0068)"),
            FactPair("Sidereal Orbit", "224.70 days"),
            FactPair("Synodic Cycle", "583.92 days (5 in 8 yrs)"),
            FactPair("Axial Tilt", "177.36° (Retrograde Spin)"),
            FactPair("Peak Magnitude", "−4.8 mag (Max Elong ~47°)"),
        ],
        sources: &[
            "NASA Venus Facts — https://science.nasa.gov/venus/",
            "Galileo Galilei, Sidereus Nuncius (1610)",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/earth",
        category: "bodies",
        title: "Earth (⊕ • Reference Geocentric Frame)",
        subtitle: "1.000 AU ecliptic baseline • 23.439° obliquity & 25,772-year precession",
        symbol: "⊕",
        astronomy: "Astronomical charts measure geocentric apparent longitudes along the plane of Earth's orbit (the ecliptic), inclined ~23.439° to Earth's rotational equator. Earth moves fastest near early-January perihelion (0.983 AU, 30.29 km/s) and slowest near early-July aphelion (1.017 AU, 29.29 km/s)—making Northern Hemisphere astronomical spring and summer ~7 days longer than autumn and winter.",
        astrology: "In heliocentric or planetary-view modes, Earth occupies the exact 180° opposite ecliptic longitude of the geocentric Sun. PARABOLA uses Earth's J2000 equatorial vector directly to calculate seasons and parallax across all observers.",
        preparation_notes: "Lunisolar gravitational torque slowly pivots Earth's spin axis clockwise at 50.29\"/yr (~1° per 71.6 years), separating the Tropical equinox frame from fixed stars and Sidereal ayanamsas.",
        keywords: &[
            "Earth",
            "Blue Marble",
            "Apollo 17",
            "Ecliptic",
            "Obliquity",
            "Precession",
        ],
        related_slugs: &[
            "kb://astronomy/equinoxes-solstices-precession",
            "kb://astronomy/perigee-apogee-apsides",
            "kb://bodies/sun",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/earth.jpg"),
        nasa_id: Some("AS17-148-22727"),
        nasa_credit: Some("NASA / Apollo 17 Crew"),
        nasa_url: Some("https://science.nasa.gov/earth/"),
        science_facts: &[
            FactPair("Mean Radius", "6,371.0 km"),
            FactPair("Perihelion – Aphelion", "0.9833 – 1.0167 AU"),
            FactPair("Tropical / Sidereal Yr", "365.2422 / 365.2564 d"),
            FactPair("Axial Obliquity", "23.439° (decreasing)"),
            FactPair("Precession Cycle", "~25,772 years"),
            FactPair("Solar Constant", "1,361 W/m² at 1 AU"),
        ],
        sources: &[
            "NASA Earth Facts — https://science.nasa.gov/earth/",
            "IAU SOFA Precession Model",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/mars",
        category: "bodies",
        title: "Mars (♂ • Terrestrial Desert World)",
        subtitle: "25.19° axial tilt (Earth-like seasons) • Eccentric opposition brightness",
        symbol: "♂",
        astronomy: "Orbiting at 1.5237 AU with marked eccentricity (0.0934), Mars alternates between bright 'perihelic' oppositions (~0.38 AU, −2.9 mag) and dimmer 'aphelic' oppositions (~0.68 AU, −1.4 mag). Its 25.19° axial obliquity and 24h 39m solar day create unmistakable spring, summer, autumn, and winter polar CO₂ ice-cap retreats tracked via Areocentric Solar Longitude (L_s).",
        astrology: "Retrogrades roughly every 26 months (synodic period 779.94 days) centered at Earth-Mars opposition, tracing wide z-shaped or looped apparent sky tracks due to changing orbital inclination near opposition.",
        preparation_notes: "PARABOLA reports Mars's live L_s solar longitude, subsolar latitude, and Northern/Southern Martian seasons via Laminar One + IAU WGCCRE pole vectors.",
        keywords: &[
            "Mars",
            "Hubble",
            "Areocentric Ls",
            "Opposition",
            "Retrograde",
        ],
        related_slugs: &[
            "kb://astronomy/planetary-phases-and-seasons",
            "kb://astronomy/retrograde-and-synodic-cycles",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/mars.jpg"),
        nasa_id: Some("PIA00407"),
        nasa_credit: Some("NASA / JPL-Caltech / MSSS"),
        nasa_url: Some("https://science.nasa.gov/mars/"),
        science_facts: &[
            FactPair("Mean Radius", "3,389.5 km (0.532 × Earth)"),
            FactPair("Semi-Major Axis", "1.5237 AU (e = 0.0934)"),
            FactPair("Sidereal Orbit", "686.98 days (~1.881 yr)"),
            FactPair("Synodic Period", "779.94 days"),
            FactPair("Axial Tilt", "25.19° (Strong Seasons)"),
            FactPair("Day Length (Sol)", "24 h 39 m 35 s"),
        ],
        sources: &[
            "NASA Mars Exploration — https://science.nasa.gov/mars/",
            "NASA Mars24 Solar Longitude Standard (Allison & McEwen)",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/jupiter",
        category: "bodies",
        title: "Jupiter (♃ • Solar System Mass Anchor Giant)",
        subtitle: "11.86-year orbit • 2.5× mass of all other planets & Galilean moons",
        symbol: "♃",
        astronomy: "Containing 2.5 times the combined mass of all other Solar System planets, Jupiter shields inner worlds via gravitational scattering and anchors the Asteroid Belt's Kirkwood gaps. Rotating in under 10 hours with only 3.13° axial tilt (negligible seasons), Jupiter's banded cloud tops and Great Red Spot outshine every planet except Venus and peak-opposition Mars.",
        astrology: "Sweeps roughly one zodiac sign per year (~30°/yr) with ~121-day annual retrograde arcs every 398.9 days, pairing with Saturn every 19.86 years in the Great Conjunction cycle.",
        preparation_notes: "Ordinary 10×50 binoculars resolve Io, Europa, Ganymede, and Callisto—the four moons whose discovery by Galileo in January 1610 forms a cornerstone in PARABOLA's classical library.",
        keywords: &[
            "Jupiter",
            "Juno",
            "Galilean Moons",
            "11.86 Years",
            "Great Conjunction",
        ],
        related_slugs: &[
            "kb://transits/jupiter-return",
            "kb://cycles/great-conjunction",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/jupiter.jpg"),
        nasa_id: Some("PIA22946"),
        nasa_credit: Some("NASA / JPL-Caltech / SwRI / MSSS / Kevin M. Gill"),
        nasa_url: Some("https://science.nasa.gov/jupiter/"),
        science_facts: &[
            FactPair("Mean Radius", "69,911 km (11.0 × Earth)"),
            FactPair("Mass", "1.898 × 10²⁷ kg (317.8 M⊕)"),
            FactPair("Semi-Major Axis", "5.204 AU (4,332.6 d)"),
            FactPair("Synodic Period", "398.88 days"),
            FactPair("Axial Tilt", "3.13° (Minimal Seasons)"),
            FactPair("Rotation Period", "9 h 55 m 30 s"),
        ],
        sources: &[
            "NASA Jupiter Science — https://science.nasa.gov/jupiter/",
            "NASA NSSDCA Jupiter Fact Sheet",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/saturn",
        category: "bodies",
        title: "Saturn (♄ • Ringed Chronokrator Giant)",
        subtitle: "29.46-year orbit • 26.73° seasonal ring-plane tilt cycle",
        symbol: "♄",
        astronomy: "Orbiting at 9.58 AU every 29.457 Julian years, Saturn has a bulk density lower than liquid water (0.687 g/cm³) and an iconic 282,000-km-wide ring system of nearly pure water ice averaging meters thick. Because Saturn's 26.73° axial tilt mirrors Earth's obliquity, it experiences dramatic 7.4-year seasons—causing the rings to turn completely edge-on twice per Saturnian year (August 2009 and March 2025) and alter Saturn's visual magnitude (computed via Mallama-Hilton ring factor in swe_pheno_ut).",
        astrology: "Known across classical texts as Chronokrator (Timekeeper) for its ~29.5-year return and crisp visibility (~0.0 to +0.8 mag) moving ~12.2°/year.",
        preparation_notes: "Notice how Saturn's ring-plane crossings in 2009 and 2025 correspond directly to Saturn L_s ≈ 0° / 180° in PARABOLA's seasonal telemetry readout.",
        keywords: &[
            "Saturn",
            "Cassini",
            "Rings",
            "Saturn Return",
            "Ring Equinox",
        ],
        related_slugs: &[
            "kb://transits/saturn-return",
            "kb://astronomy/planetary-phases-and-seasons",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA11141"),
        nasa_credit: Some("NASA / JPL-Caltech / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[
            FactPair("Mean Radius", "58,232 km (9.1 × Earth)"),
            FactPair("Semi-Major Axis", "9.583 AU (e = 0.0565)"),
            FactPair("Orbital Period", "29.457 Julian yrs"),
            FactPair("Synodic Period", "378.09 days"),
            FactPair("Axial Tilt", "26.73° (~7.4 yr/season)"),
            FactPair("Ring Span", "~282,000 km (<30 m thick)"),
        ],
        sources: &[
            "NASA Saturn Science — https://science.nasa.gov/saturn/",
            "Ring Magnitude Model (Mallama & Hilton 2018)",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/uranus",
        category: "bodies",
        title: "Uranus (♅ • Sideways Ice Giant)",
        subtitle: "84.02-year orbit • Extreme 97.77° axial obliquity (42-year polar day/night)",
        symbol: "♅",
        astronomy: "Discovered telescopically by William Herschel on March 13, 1781, Uranus is a cold ice giant (water, ammonia, methane ices over rock) orbiting at 19.19 AU every 84.02 years. Rolled 97.77° onto its side, each Uranian pole endures roughly 42 continuous Earth years of sunlight followed by 42 years of darkness—driving stark seasonal hemispheric shifts across its 21-year quarters.",
        astrology: "Averaging ~+5.7 visual magnitude, Uranus straddles the naked-eye limit in dark skies and spends ~7 years per zodiac sign, placing the opposition at ~age 42.",
        preparation_notes: "Trace along the ecliptic using binoculars from PARABOLA's Night Sky planetarium mode to spot its subtle pale-cyan pinpoint disk.",
        keywords: &["Uranus", "Voyager 2", "Ice Giant", "Axial Tilt", "84 Years"],
        related_slugs: &[
            "kb://transits/uranus-opposition",
            "kb://astronomy/planetary-phases-and-seasons",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/uranus.jpg"),
        nasa_id: Some("PIA18182"),
        nasa_credit: Some("NASA / JPL-Caltech / Voyager 2"),
        nasa_url: Some("https://science.nasa.gov/uranus/"),
        science_facts: &[
            FactPair("Mean Radius", "25,362 km (4.0 × Earth)"),
            FactPair("Semi-Major Axis", "19.191 AU"),
            FactPair("Orbital Period", "84.02 Julian yrs"),
            FactPair("Axial Tilt", "97.77° (Sideways Spin)"),
            FactPair("Polar Day / Night", "~42 Earth yrs each"),
            FactPair("Visual Magnitude", "+5.4 to +6.0 mag"),
        ],
        sources: &[
            "NASA Uranus Science — https://science.nasa.gov/uranus/",
            "NASA Voyager 2 Uranus Fact Sheet",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/neptune",
        category: "bodies",
        title: "Neptune (♆ • Outer Methane Ice Giant)",
        subtitle: "164.8-year orbit • First planet discovered via gravitational perturbation math",
        symbol: "♆",
        astronomy: "Never visible to the naked eye (+7.8 mag), Neptune was mathematically predicted independently by Urbain Le Verrier and John Couch Adams from unexplained anomalies in Uranus's orbit, then observed telescopically by Johann Galle on September 23, 1846. At 30.07 AU, sunlight is ~900× fainter than at Earth, yet internal heat drives supersonic winds exceeding 2,000 km/h across 41-year Neptunian seasons.",
        astrology: "Completed its very first full orbital revolution since discovery in July 2011; moves roughly 2.2° per year (~14 years per sign).",
        preparation_notes: "Requires 7×50 binoculars or small telescope; sweeps only ~0.006°/day against background stars.",
        keywords: &[
            "Neptune",
            "Voyager 2",
            "Perturbation",
            "164.8 Years",
            "Ice Giant",
        ],
        related_slugs: &["kb://cycles/outer-triple", "kb://bodies/pluto"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/neptune.jpg"),
        nasa_id: Some("PIA01492"),
        nasa_credit: Some("NASA / JPL / Voyager 2"),
        nasa_url: Some("https://science.nasa.gov/neptune/"),
        science_facts: &[
            FactPair("Mean Radius", "24,622 km"),
            FactPair("Semi-Major Axis", "30.07 AU (4.5B km)"),
            FactPair("Orbital Period", "164.79 Julian yrs"),
            FactPair("Axial Tilt", "28.32° (~41 yr/season)"),
            FactPair("Discovery Date", "Sep 23, 1846 (Math)"),
            FactPair("Visual Magnitude", "+7.7 to +8.0 mag"),
        ],
        sources: &[
            "NASA Neptune Science — https://science.nasa.gov/neptune/",
            "NASA Voyager 2 Neptune Encounter Data",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/pluto",
        category: "bodies",
        title: "Pluto (♇ • Kuiper Belt Dwarf Planet)",
        subtitle: "247.9-year 3:2 resonant orbit • 17.16° inclination & asymmetric sign speed",
        symbol: "♇",
        astronomy: "Revealed in crisp detail by NASA's New Horizons flyby in July 2015, Pluto spans 2,377 km in diameter with a nitrogen-ice Sputnik Planitia basin and water-ice mountains. Its highly eccentric (0.2488) and 17.16°-inclined orbit brings it inside Neptune's orbit at perihelion (29.66 AU, 1979–1999) out to 49.31 AU aphelion—causing sign transit durations to vary from ~11.5 years (Scorpio) to ~31 years (Taurus).",
        astrology: "Tracked in PARABOLA over the full 30,390-year JPL DE441 barycentric span; reaches high ecliptic latitudes (up to ±17° Out of Ecliptic Plane).",
        preparation_notes: "At ~+14.3 mag, Pluto requires medium-to-large amateur telescopes (~250 mm aperture) visually.",
        keywords: &[
            "Pluto",
            "New Horizons",
            "Kuiper Belt",
            "3:2 Resonance",
            "248 Years",
        ],
        related_slugs: &[
            "kb://cycles/saturn-pluto",
            "kb://cycles/uranus-pluto",
            "kb://cycles/outer-triple",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/pluto.jpg"),
        nasa_id: Some("PIA19952"),
        nasa_credit: Some("NASA / JHUAPL / SwRI / New Horizons"),
        nasa_url: Some("https://science.nasa.gov/dwarf-planets/pluto/"),
        science_facts: &[
            FactPair("Mean Radius", "1,188.3 km"),
            FactPair("Orbit Span", "29.66 – 49.31 AU (e=0.249)"),
            FactPair("Orbital Period", "247.94 Julian yrs"),
            FactPair("Orbital Inclination", "17.16° to Ecliptic"),
            FactPair("Axial Tilt", "122.53°"),
            FactPair("Companion", "Charon (Binary Barycenter)"),
        ],
        sources: &[
            "NASA Pluto & New Horizons — https://science.nasa.gov/dwarf-planets/pluto/",
            "JPL DE441 Kuiper-Belt Integration",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/chiron",
        category: "bodies",
        title: "2060 Chiron / 95P (⚷ • Prototype Centaur)",
        subtitle: "50.4-year planet-crossing orbit bridging Saturn & Uranus",
        symbol: "⚷",
        astronomy: "Discovered by Charles Kowal in 1977, 2060 Chiron (~218 km wide) was the first recognized member of the 'Centaur' population—icy planetesimals scattered inward from the Kuiper Belt into dynamically chaotic, planet-crossing orbits between the giant planets. At perihelion (~8.47 AU inside Saturn's orbit), Chiron sublimes volatile ices into an active cometary coma (dual-designated 95P/Chiron).",
        astrology: "Due to high eccentricity (0.379), sign residence ranges unevenly from under 2 years (Libra) to over 8 years (Aries), returning to its natal longitude around ages 49–51.",
        preparation_notes: "PARABOLA computes Chiron directly from Laminar One main asteroid elements across multi-century DE441 ranges.",
        keywords: &["Chiron", "Centaur", "2060 Chiron", "95P", "Planetesimal"],
        related_slugs: &[
            "kb://transits/chiron-return",
            "kb://bodies/saturn",
            "kb://bodies/uranus",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/minor_body.jpg"),
        nasa_id: Some("PIA21906"),
        nasa_credit: Some("NASA / JPL-Caltech / Dawn Mission (Comparative Minor Body)"),
        nasa_url: Some("https://science.nasa.gov/solar-system/asteroids/"),
        science_facts: &[
            FactPair("Minor Planet #", "2060 Chiron / Comet 95P"),
            FactPair("Estimated Diameter", "~218 km"),
            FactPair("Perihelion – Aphelion", "8.47 – 18.89 AU (e=0.379)"),
            FactPair("Orbital Period", "50.42 years"),
            FactPair("Inclination", "6.93° to Ecliptic"),
            FactPair("Class", "Active Centaur (Ringed)"),
        ],
        sources: &[
            "NASA Solar System Minor Bodies — https://science.nasa.gov/solar-system/asteroids/",
            "JPL Small-Body Database 2060 Chiron",
        ],
    },
    // ── HISTORICAL COMETS (guest-stars.csv) ─────────────────────────────────
    ArticleDef {
        slug: "kb://comets/comet",
        category: "comets",
        title: "Comet (Broom Star • Guest Star)",
        subtitle: "Icy Solar System visitor • coma and tail near perihelion • recorded since antiquity",
        symbol: "☄",
        astronomy: "A comet is a small icy body that, when passing close to the Sun, warms and releases gas in a process called outgassing, producing a visible atmosphere (coma) and often a tail that points away from the Sun. Short-period comets (like Halley, ~76 years) return on human timescales; long-period comets may never be seen again. Historical records in guest-stars.csv span ~687 BCE to the modern era, with 'comet' rows from Chinese annals, Babylonian diaries, and Greek and Roman sources.",
        astrology: "Traditionally read as omens and portents—'broom stars' sweeping away the old, heralds of change, war, famine, or the death of great men. PARABOLA overlays historical comet events on a chart's date when they fall within the visibility window, and flags them as nighttime-visible when the Sun is below −6° at the observer's location.",
        preparation_notes: "Comet records are historical observations, not computed ephemerides: PARABOLA shows *that* a comet was seen and *where* it was reported, not its orbital position. Visibility is estimated from solar altitude (nighttime only) plus region match against the record.",
        keywords: &["Comet", "Broom Star", "Guest Star", "Halley", "Swift-Tuttle", "Coma", "Tail", "Omen"],
        related_slugs: &[
            "kb://comets/comet-or-nova-unclear",
            "kb://comets/halleys-comet",
            "kb://comets/comet-swift-tuttle",
            "kb://astronomy/syzygy",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Type", "Small Solar System body (ice, dust, rock)"),
            FactPair("Coma", "Gaseous atmosphere released near the Sun"),
            FactPair("Tail", "Points anti-sunward, driven by solar wind & radiation pressure"),
            FactPair("Short-period example", "Halley's Comet, ~76-year orbit"),
            FactPair("Historical records", "1090 'comet' rows in guest-stars.csv"),
        ],
        sources: &[
            "guest-stars.csv — PARABOLA historical guest-star catalogue",
            "NASA Comet Science — https://science.nasa.gov/solar-system/comets/",
        ],
    },
    ArticleDef {
        slug: "kb://comets/comet-or-nova-unclear",
        category: "comets",
        title: "Comet or Nova (Unclear)",
        subtitle: "Historical 'guest star' whose nature is uncertain • comet vs nova ambiguity",
        symbol: "☄",
        astronomy: "Some historical 'guest star' records cannot be confidently assigned to either a comet (moving, tailed) or a nova (stationary new star). Chinese, Babylonian, and European sources list ~106 such cases in guest-stars.csv, often marked 'uncertain' trust. Modern retro-analysis sometimes resolves them (e.g. a 134 BCE guest star may have been a T Coronae Borealis outburst).",
        astrology: "Even when the object's nature is unknown, its appearance as a 'new star' carried weight as a portent. The ambiguity itself is part of the record—ancient observers saw something unexpected in the sky and noted it without being able to classify it.",
        preparation_notes: "Treat as a historical event overlay, not a computed body. Cross-check against the 'nova' / 'guest star' records for the same date.",
        keywords: &["Comet or Nova", "Unclear", "Guest Star", "Historical", "Ambiguous"],
        related_slugs: &[
            "kb://comets/comet",
            "kb://traditions/guest-stars",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Category", "Uncertain historical sky object"),
            FactPair("Comet-like", "May have tail or motion"),
            FactPair("Nova-like", "May be stationary new star"),
            FactPair("Records in guest-stars.csv", "106 uncertain comet/nova rows"),
        ],
        sources: &[
            "guest-stars.csv — PARABOLA historical guest-star catalogue",
        ],
    },
    ArticleDef {
        slug: "kb://comets/halleys-comet",
        category: "comets",
        title: "Halley's Comet (1P/Halley)",
        subtitle: "~76-year periodic comet • earliest confirmed return 240 BCE",
        symbol: "☄",
        astronomy: "1P/Halley is a short-period comet with an orbital period of roughly 76 years. Its appearances are recorded in guest-stars.csv at 240 BCE (the earliest generally accepted return, from Chinese Shiji records), 164 BCE, 87 BCE, and many later returns. It was the first comet recognized as periodic, after Edmund Halley used Newtonian mechanics to predict its 1758 return.",
        astrology: "Halley's Comet has long been read as a herald of major events—its 1066 appearance was depicted on the Bayeux Tapestry before the Norman Conquest, and its 1456 passage coincided with the Ottoman siege of Belgrade. In PARABOLA it is flagged when its recorded date falls within the chart's visibility window.",
        preparation_notes: "guest-stars.csv records historical sightings; PARABOLA does not compute Halley's orbit. Match by date and region.",
        keywords: &["Halley's Comet", "1P/Halley", "Periodic Comet", "76 Years", "Bayeux Tapestry"],
        related_slugs: &[
            "kb://comets/comet",
            "kb://astronomy/syzygy",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Designation", "1P/Halley"),
            FactPair("Orbital Period", "~76 years"),
            FactPair("Earliest Confirmed Record", "240 BCE (Chinese Shiji)"),
            FactPair("Type", "Short-period comet (Halley-type)"),
        ],
        sources: &[
            "guest-stars.csv — PARABOLA historical guest-star catalogue",
            "NASA JPL Small-Body Database 1P/Halley",
        ],
    },
    ArticleDef {
        slug: "kb://comets/comet-swift-tuttle",
        category: "comets",
        title: "Comet Swift–Tuttle (109P)",
        subtitle: "Perseid meteor shower parent • 133-year period • 69 BCE guest star",
        symbol: "☄",
        astronomy: "109P/Swift–Tuttle is a periodic comet with an ~133-year orbit and the parent body of the Perseid meteor shower. A 69 BCE Chinese 'guest star' record (Hanshu 26, near Guansuo) has been identified by Yau, Yeomans and Weissman (1994) as a Swift–Tuttle apparition, with perihelion on 27 August 69 BCE.",
        astrology: "The Perseid meteors—Swift–Tuttle's debris trail—peak each August and have been observed as 'tears of Saint Lawrence' since medieval times. The comet itself appears in guest-stars.csv as a 69 BCE Chinese guest star, showing how ancient 'new star' records can be matched to known periodic comets.",
        preparation_notes: "Identification of the 69 BCE guest star with Swift–Tuttle is scholarly consensus but not certain. PARABOLA shows the record as reported.",
        keywords: &["Comet Swift-Tuttle", "109P", "Perseid Meteor Shower", "69 BCE", "Hanshu"],
        related_slugs: &[
            "kb://comets/comet",
            "kb://stargazing/meteor-showers",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Designation", "109P/Swift–Tuttle"),
            FactPair("Orbital Period", "~133 years"),
            FactPair("Meteor Shower", "Perseids (August)"),
            FactPair("69 BCE Record", "Chinese guest star near Guansuo (Hanshu 26)"),
        ],
        sources: &[
            "guest-stars.csv — PARABOLA historical guest-star catalogue",
            "Yau, Yeomans & Weissman 1994 — https://doi.org/10.1093/mnras/266.2.305",
        ],
    },
    ArticleDef {
        slug: "kb://bodies/lunar-nodes",
        category: "bodies",
        title: "Lunar Nodes (☊ North • ☋ South)",
        subtitle: "Ecliptic plane intersection axis • 18.613-year retrograde regression",
        symbol: "☊",
        astronomy: "Rather than physical masses, the Lunar Nodes are the two opposing geometric points where the Moon's 5.145°-inclined orbital plane pierces the ecliptic plane (North/Ascending crossing from south to north; South/Descending opposite at 180°). Solar tidal torques pull this intersection backward along the ecliptic at −19.35°/yr, driving the 173.31-day eclipse seasons and the 18.613-year Lunar Standstill cycle.",
        astrology: "Every solar and lunar eclipse requires New or Full Moon syzygy near ☊ or ☋. Mean Node smooths short-term solar perturbations; True Node oscillates through stationary turns every few weeks.",
        preparation_notes: "Watch the 2024–2026 eclipse seasons track through the Pisces–Virgo / Aries–Libra nodal transition as the Moon completes its Major Lunar Standstill.",
        keywords: &[
            "Lunar Nodes",
            "Rahu",
            "Ketu",
            "Draconic Cycle",
            "Eclipse Axis",
            "18.6 Years",
        ],
        related_slugs: &[
            "kb://astronomy/syzygy",
            "kb://transits/nodal-return",
            "kb://astronomy/ecliptic-declination-out-of-bounds",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/eclipses/"),
        science_facts: &[
            FactPair("Nodal Period", "18.613 years (6,798.4 d)"),
            FactPair("Mean Motion", "−3'10.6\" / day (Retrograde)"),
            FactPair("Draconic Month", "27.21222 days"),
            FactPair("Eclipse Year", "346.62 days"),
            FactPair("Lunar Plane Tilt", "5.145° to Ecliptic"),
            FactPair("Solar Eclipse Limit", "|λ_Sun − λ_Node| ≤ 18.5°"),
        ],
        sources: &[
            "NASA Eclipse Science — https://science.nasa.gov/moon/eclipses/",
            "Explanatory Supplement to the Astronomical Almanac",
        ],
    },
    // ── CORE ASTRONOMICAL CONCEPTS RELEVANT TO ASTROLOGERS ───────────────────
    ArticleDef {
        slug: "kb://astronomy/galactic-center",
        category: "astronomy",
        title: "Galactic Center (Sagittarius A* • IAU Sgr Region)",
        subtitle: "4.3 million M☉ supermassive black hole • ~27°10' Sagittarius (2026 Tropical)",
        symbol: "✦G",
        astronomy: "Located 8.178 kpc (~26,670 light-years) away toward the constellation Sagittarius, the Galactic Center hosts Sagittarius A* (Sgr A*), a ~4.3-million-solar-mass supermassive black hole directly imaged by the Event Horizon Telescope. Its IAU 1958 coordinate origin lies at J2000 RA 17h45m40.04s, Dec −29°00'28.1\" (ecliptic longitude ~266°51' at J2000, precessing +50.29\"/yr to ~27°10' Sagittarius in 2026, ~5.6° south of the ecliptic). Because the Solar System orbits Sgr A* at ~220–230 km/s tilted ~60.2° to the Milky Way disk, the plane of our galaxy cuts sharply across the zodiac near ~27° Sagittarius and ~27° Gemini.",
        astrology: "Serves both as a prominent fixed deep-sky reference point (~27° Sagittarius Tropical) and as the 0° Sagittarius anchor in galactic-aligned sidereal systems (available in PARABOLA's Laminar One Sidereal modes: SE_SIDM_GALCENT_0SAG and SE_SIDM_GALEQU_IAU1958).",
        preparation_notes: "Dark-sky observers in Northern summer or Southern winter can spot the dense Lagoon, Trifid, and Pipe star clouds framing the Galactic Bulge low above the Sagittarius horizon.",
        keywords: &[
            "Galactic Center",
            "Sagittarius A*",
            "Milky Way",
            "Chandra",
            "Spitzer",
            "27 Sagittarius",
        ],
        related_slugs: &[
            "kb://astronomy/equinoxes-solstices-precession",
            "kb://astronomy/fixed-stars-and-proper-motion",
            "kb://stargazing/milky-way-core",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/galactic_center.jpg"),
        nasa_id: Some("PIA12348"),
        nasa_credit: Some("NASA / JPL-Caltech / ESA / CXC / STScI (Hubble + Spitzer + Chandra)"),
        nasa_url: Some(
            "https://science.nasa.gov/universe/exoplanets/our-milky-way-galaxy-how-do-we-know-what-it-looks-like/",
        ),
        science_facts: &[
            FactPair("Distance", "8.178 kpc (~26,670 ly)"),
            FactPair("Central SMBH Mass", "~4.30 × 10⁶ Solar Masses"),
            FactPair("2026 Tropical Lon", "~27°10' Sagittarius (267.17°)"),
            FactPair("Ecliptic Latitude", "−5.61° South of Ecliptic"),
            FactPair("Solar Gal. Orbit", "~225–250 Myr at ~230 km/s"),
            FactPair("Galactic Tilt", "60.2° to Ecliptic Plane"),
        ],
        sources: &[
            "NASA / JPL PIA12348 Great Observatories Galactic Core Composite",
            "ESO GRAVITY Collaboration (Abuter et al.) & Event Horizon Telescope (Sgr A*)",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/syzygy",
        category: "astronomy",
        title: "Syzygy (Collinear Gravitational Alignment)",
        subtitle: "New Moon, Full Moon, eclipses, transits & maximal tidal alignment",
        symbol: "☌☍",
        astronomy: "From the Ancient Greek 'syzygia' (yoking together), a syzygy occurs whenever three celestial bodies align approximately along a straight line in space—principally Sun, Earth, and Moon at 0° conjunction (New Moon) and 180° opposition (Full Moon). During syzygy, solar and lunar tidal potentials add constructively, producing Spring Tides with ~40% greater coastal range than quadrature Neap Tides. When syzygy also falls near the Moon's orbital nodes (latitudes under ~±1.5° at New or ±1.0° at Full Moon), solar or lunar eclipses take place; Mercury and Venus transits across the solar disk are rarer planetary syzygies.",
        astrology: "Hellenistic astrology (Ptolemy's Tetrabiblos, Vettius Valens) treated the pre-natal syzygy—the last New or Full Moon preceding birth—as a foundational chronological anchor for length-of-life, profection, and eclipse sensitivity.",
        preparation_notes: "Pair PARABOLA's Pattern Search 'Separate by Moon Phases' with 'Eclipse Only' to distinguish ordinary monthly syzygies from nodal eclipse syzygies.",
        keywords: &[
            "Syzygy",
            "New Moon",
            "Full Moon",
            "Eclipse",
            "Spring Tide",
            "Opposition",
            "Conjunction",
        ],
        related_slugs: &[
            "kb://lunations/eclipses",
            "kb://astronomy/perigee-apogee-apsides",
            "kb://aspects/conjunction",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/solar_eclipse.jpg"),
        nasa_id: Some("AFRC2017-0233-009"),
        nasa_credit: Some("NASA / Carla Thomas (Armstrong Flight Research Center)"),
        nasa_url: Some("https://science.nasa.gov/eclipses/"),
        science_facts: &[
            FactPair("Syzygy Elongations", "0° (Conj.) & 180° (Opp.)"),
            FactPair("Tidal Effect", "Constructive Spring Tides"),
            FactPair("Saros Eclipse Cycle", "18 yrs 11.3 d (223 lunations)"),
            FactPair("Node Margin (Solar)", "±15.4° – 18.5° along ecliptic"),
            FactPair("Node Margin (Lunar)", "±9.6° – 12.2° along ecliptic"),
            FactPair("Moon Disk Match", "~0.5° (~400× smaller, ~400× closer)"),
        ],
        sources: &[
            "NASA Eclipse Science & Geometry — https://science.nasa.gov/eclipses/",
            "Claudius Ptolemy, Tetrabiblos Book III (Pre-natal Syzygy)",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/perigee-apogee-apsides",
        category: "astronomy",
        title: "Perigee, Apogee & Orbital Apsides",
        subtitle: "Kepler's Second Law • Closest/farthest distance, angular speed & supermoons",
        symbol: "◉",
        astronomy: "No planetary or lunar orbit is a perfect circle: every ellipse has two apsides—its closest point (Perigee for Earth-orbiting Moon; Perihelion for Sun-orbiting planets) and its farthest point (Apogee / Aphelion). By Kepler's Second Law (conservation of angular momentum, r²θ' = const), every body sweeps its fastest ecliptic speed at periapsis and slowest at apoapsis. At lunar perigee (~356,500–363,300 km), the Moon appears ~14% wider in angular diameter and ~30% brighter than at apogee (~405,500–406,700 km). When Full Moon coincides with perigee, tidal forcing reaches a Proxigean Spring Tide.",
        astrology: "The Moon's Black Moon / Mean Apogee ('Lilith') tracks the Moon's apogee axis, advancing slowly prograde in ~8.85 years. PARABOLA computes live `swe_nod_aps_ut` perigee/perihelion positions directly per chart epoch.",
        preparation_notes: "Check the Planet Inspector inside Chart View to see exact live apsidal progress (`0%` = Perigee/Perihelion, `100%` = Apogee/Aphelion) and apparent angular size in arcseconds.",
        keywords: &[
            "Perigee",
            "Apogee",
            "Perihelion",
            "Aphelion",
            "Apsides",
            "Supermoon",
            "Kepler",
        ],
        related_slugs: &[
            "kb://bodies/moon",
            "kb://astronomy/syzygy",
            "kb://lunations/full-moon",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/lunar_eclipse.jpg"),
        nasa_id: Some("MAF_20250314_BloodMoonEclipse01"),
        nasa_credit: Some("NASA / Michoud Assembly Facility"),
        nasa_url: Some("https://science.nasa.gov/moon/supermoons/"),
        science_facts: &[
            FactPair("Moon Perigee Speed", "~1.08 km/s (~15.3°/day)"),
            FactPair("Moon Apogee Speed", "~0.97 km/s (~11.8°/day)"),
            FactPair("Anomalistic Month", "27.55455 days (apse-to-apse)"),
            FactPair("Apsidal Precession", "8.85 yrs prograde (Moon)"),
            FactPair("Supermoon vs Micro", "+14% diameter / +30% light"),
            FactPair("Earth Perihelion", "~Jan 3–4 (0.9833 AU)"),
        ],
        sources: &[
            "NASA Supermoon & Lunar Orbit Overview — https://science.nasa.gov/moon/supermoons/",
            "Laminar One Apsidal Computation",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/retrograde-and-synodic-cycles",
        category: "astronomy",
        title: "Apparent Retrograde Motion & Synodic Loops",
        subtitle: "Orbital overtaking parallax • Stationary inflection points (dλ/dt = 0)",
        symbol: "℞",
        astronomy: "Planets never physically reverse in their heliocentric orbits. Apparent retrograde motion occurs purely from relative Earth–planet parallax as a faster inner orbit overtakes a slower outer orbit: just as a faster car passing another on a highway makes the slower car briefly appear to drift backward against distant mountains, Earth overtaking Mars, Jupiter, or Saturn reverses their apparent westward-to-eastward track against background constellations. Superior planets always reach minimum Earth distance and peak visual brilliance squarely around retrograde midpoint (solar opposition).",
        astrology: "Retrograde stations (S℞ / SD) mark inflection zeros of ecliptic speed (dλ/dt = 0) along the synodic cycle, emphasized in classical planetary visibility doctrines as peaks of brightness (acronychal rising) for outer planets and unseen interior passes for Venus and Mercury. Interpretively, a station emphasises the planet's significations, and tradition reads retrograde planets as working inward or with delays, which suits review, revision and finishing old business.",
        preparation_notes: "Drag any planet smoothly in PARABOLA's Watch-Hand Winding mode to watch superior planets reverse cleanly across oppositions and inferior planets loop around conjunctions.",
        keywords: &[
            "Retrograde",
            "Stationary",
            "Synodic Cycle",
            "Parallax",
            "Opposition",
            "Station",
        ],
        related_slugs: &[
            "kb://bodies/mars",
            "kb://bodies/mercury",
            "kb://astronomy/planetary-phases-and-seasons",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/mars.jpg"),
        nasa_id: Some("PIA00407"),
        nasa_credit: Some("NASA / JPL-Caltech / MSSS"),
        nasa_url: Some("https://science.nasa.gov/mars/"),
        science_facts: &[
            FactPair("Mercury Retrograde", "~21–24 days (every 116 d)"),
            FactPair("Venus Retrograde", "~40–42 days (every 584 d)"),
            FactPair("Mars Retrograde", "~72 days (every 780 d)"),
            FactPair("Jupiter Retrograde", "~121 days (every 399 d)"),
            FactPair("Saturn Retrograde", "~138 days (every 378 d)"),
            FactPair("Peak Outer Brightness", "Retrograde Midpoint (180°)"),
        ],
        sources: &[
            "NASA Mars Opposition & Retrograde Guide — https://science.nasa.gov/mars/",
            "Ptolemy Almagest & Galileo Sidereus Nuncius",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/equinoxes-solstices-precession",
        category: "astronomy",
        title: "Equinoxes, Solstices & Axial Precession",
        subtitle: "Tropical coordinate origin vs IAU constellations & Sidereal frames",
        symbol: "♈︎⚖",
        astronomy: "Earth's 23.439° tilt creates two planes intersecting at the Vernal (March) and Autumnal (September) Equinoxes. Because Earth has an equatorial bulge pulled by the Moon and Sun, its spin axis precesses westward once every ~25,772 years (~50.29\"/yr = 1° per ~71.6 years). Consequently, 0° Tropical Aries—anchored astronomically to the northern spring equinox—drifts smoothly westward across the IAU background constellations by one full sign roughly every 2,148 years.",
        astrology: "Tropical astrology aligns zodiacal degrees with Earth's seasonal solar insolation curve (L_s), whereas Sidereal systems apply an Ayanamsa offset anchored to fixed stars (Spica, Aldebaran) or the Galactic Center—all benchmarked simultaneously in PARABOLA's Laminar One engine.",
        preparation_notes: "Explore the precession rate side-by-side across millennia using PARABOLA's Sidereal Research mode or DE441 deep-time timelines.",
        keywords: &[
            "Precession",
            "Equinox",
            "Solstice",
            "Tropical",
            "Sidereal",
            "Ayanamsa",
            "Obliquity",
        ],
        related_slugs: &[
            "kb://bodies/earth",
            "kb://astronomy/galactic-center",
            "kb://astronomy/planetary-phases-and-seasons",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/earth.jpg"),
        nasa_id: Some("AS17-148-22727"),
        nasa_credit: Some("NASA / Apollo 17 Crew"),
        nasa_url: Some("https://science.nasa.gov/earth/"),
        science_facts: &[
            FactPair("Axial Precession", "50.29\"/yr (~25,772 yr cycle)"),
            FactPair("Sign Drift Time", "~2,148 years per 30°"),
            FactPair("Mean Obliquity (J2000)", "23°26'21.4\" (23.4393°)"),
            FactPair("Nutation Amplitude", "±9.21\" in 18.613 yr cycle"),
            FactPair("Solar Solstices", "Declination ±23.44° Max/Min"),
        ],
        sources: &[
            "NASA Seasons & Obliquity Science — https://science.nasa.gov/earth/",
            "IAU 2006 Fukushima-Williams Precession-Nutation (Laminar One)",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/where-is-ophiuchus",
        category: "astronomy",
        title: "Where Is Ophiuchus?",
        subtitle: "The constellation the Sun crosses every December, and why the zodiac leaves it out",
        symbol: "⛎",
        astronomy: "The zodiac's twelve signs are equal 30° slices of the ecliptic, counted from the March equinox (tropical) or from a fixed star (sidereal). The constellations are something else: 88 regions of sky with uneven borders, fixed by the International Astronomical Union in 1930 (Delporte) as lines of constant right ascension and declination for the year 1875. The ecliptic passes through thirteen of them. The Sun spends about 18 days in Ophiuchus, the Serpent-Bearer (roughly 29 November to 17 December today), only about a week in Scorpius, and about 45 days in Virgo. Because the Moon and planets wander a few degrees from the ecliptic, they also pass through Cetus, Orion, Sextans, Corvus, Crater, Scutum, Serpens and others. Precession moves the equinox about 1° every 72 years, so the thirty-degree signs and the constellations that once matched their names have drifted almost a full sign apart.",
        astrology: "PARABOLA's tropical and sidereal zodiacs keep twelve equal signs on purpose: rulerships, dignities, bounds, decans, whole-sign houses, lots, nakshatras and vargas are all built on that equal division, and none of them has a traditional meaning for Ophiuchus or for unequal constellations. The Sky view is for people who want to see the sky itself, as astronomical and true-sky astrologers do. Each body is placed in the IAU constellation its apparent position falls in at the chart's moment, using the official boundaries, and the wheel is replaced by a map of the ecliptic band. Techniques that depend on 30° signs are shown as not defined in that mode rather than adapted. Aspects are measured as the real angle between two bodies in the sky, latitude included, and positions are the ones seen from the chart's place. Declinations, midpoints and quadrant houses still apply, because they don't depend on signs. Any meaning you read into a constellation placement is your own exploration, not an established method.",
        preparation_notes: "Open any chart and choose Sky above the wheel to see its planets among the real constellations and fixed stars. To read every new chart that way, pick Actual sky as the zodiac in Chart defaults.",
        keywords: &[
            "Ophiuchus",
            "13th sign",
            "thirteenth sign",
            "Serpent-Bearer",
            "constellation",
            "IAU boundaries",
            "actual sky",
            "astronomical zodiac",
            "precession",
        ],
        related_slugs: &[
            "kb://astronomy/equinoxes-solstices-precession",
            "kb://traditions/ayanamsa-sidereal-zodiac",
            "kb://astronomy/fixed-stars-and-proper-motion",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Constellations", "88 (IAU, 1922; borders 1930)"),
            FactPair("Crossed by the ecliptic", "13, including Ophiuchus"),
            FactPair("Sun in Ophiuchus", "~29 Nov – 17 Dec (about 18 days)"),
            FactPair("Sun in Scorpius", "~23 – 29 Nov (about 7 days)"),
            FactPair("Boundary epoch", "B1875.0 equator and equinox"),
            FactPair("Precession", "~1° per 72 years"),
        ],
        sources: &[
            "Delporte, E. (1930). Délimitation scientifique des constellations. IAU.",
            "Roman, N. G. (1987). Identification of a Constellation from a Position. PASP 99, 695 (CDS VI/42).",
            "IAU — The Constellations: https://www.iau.org/public/themes/constellations/",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/planetary-phases-and-seasons",
        category: "astronomy",
        title: "Planetary Phases, Disk Size & Seasonal Cycles (L_s)",
        subtitle: "Optical illumination physics (`swe_pheno_ut`) & IAU spin-pole seasons",
        symbol: "◐",
        astronomy: "Every non-luminous Solar System body exhibits sunlight illumination phases governed by its Sun–Planet–Earth phase angle: Venus and Mercury swing from full (0% phase angle near superior conjunction) down to razor-thin crescents near inferior conjunction, while outer planets never exceed small gibbous phase angles (Mars up to ~47°, Jupiter ≤12°, Saturn ≤6.4°). Meanwhile, combining Laminar One heliocentric J2000 equatorial vectors with IAU/NASA WGCCRE spin poles computes true planetocentric solar longitude (L_s) and seasons for Earth (23.4°), Mars (25.2°), Saturn (26.7°), Uranus (97.8°), Neptune (28.3°), and Pluto (122.5°).",
        astrology: "Enables examining heliacal visibility phases (Morning Star vs Evening Star, Combust, Cazimi, Dichotomy) and each planet's own hemispheric solar season alongside traditional chart longitudes.",
        preparation_notes: "Open any planet in Chart View -> Planet Inspector or run `parabola kb phenomena` to read live phase illumination %, apparent arcsecond diameter, magnitude, and seasonal L_s.",
        keywords: &[
            "Planetary Phase",
            "Mars Seasons",
            "Saturn Rings",
            "Solar Longitude",
            "swe_pheno_ut",
        ],
        related_slugs: &[
            "kb://bodies/venus",
            "kb://bodies/mars",
            "kb://bodies/saturn",
            "kb://bodies/uranus",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA11141"),
        nasa_credit: Some("NASA / JPL-Caltech / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[
            FactPair("Venus Phase Range", "0% – 100% ( Crescent – Full )"),
            FactPair("Mars Max Phase Defect", "~87% Min Lit (Phase Angle ~47°)"),
            FactPair("Saturn Season Span", "~7.4 Earth yrs per season"),
            FactPair("Uranus Season Span", "~21.0 Earth yrs per season"),
            FactPair("Mercury / Jupiter", "<4° tilt (Virtually Seasonless)"),
        ],
        sources: &[
            "NASA / IAU WGCCRE 2015 Cartographic Coordinates Report",
            "Laminar One (Mallama & Hilton 2018)",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/fixed-stars-and-proper-motion",
        category: "astronomy",
        title: "Fixed Stars, Spectral Color & Proper Motion",
        subtitle: "3D space velocities, parallax distances & epoch precession across millennia",
        symbol: "★",
        astronomy: "Although classical astronomers called background stars 'fixed' relative to fast-wandering planets, every star moves through three-dimensional Milky Way space. Across decades and millennia, nearby stars measurably shift position via transverse proper motion (e.g., Sirius −1.34\"/yr at 8.6 ly, Arcturus 2.28\"/yr at 37 ly, Barnard's Star 10.3\"/yr at 5.96 ly) superimposed atop Earth's faster 50.29\"/yr axial precession.",
        astrology: "Conjunctions and horizon parans with bright ecliptic/zodiacal stars (Regulus, Aldebaran, Antares, Fomalhaut, Spica, Sirius) require epoch-exact precession from J2000—handled natively across PARABOLA's 144-star sky catalog and `swe_fixstar2_ut`.",
        preparation_notes: "In Night Sky Planetarium mode, tap any star to inspect its J2000 coordinates, B-V spectral color temperature index, and live visual magnitude.",
        keywords: &[
            "Fixed Stars",
            "Proper Motion",
            "Sirius",
            "Regulus",
            "Parallax",
            "Hubble",
        ],
        related_slugs: &[
            "kb://astronomy/galactic-center",
            "kb://astronomy/equinoxes-solstices-precession",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/deep_sky.jpg"),
        nasa_id: Some("PIA15415"),
        nasa_credit: Some("NASA / JPL-Caltech / GALEX (Cygnus Loop Supernova Remnant)"),
        nasa_url: Some("https://science.nasa.gov/universe/stars/"),
        science_facts: &[
            FactPair("Sirius Distance", "8.60 light-years (−1.46 mag)"),
            FactPair("Regulus (Leo)", "79 ly (Crossed into Virgo 2011)"),
            FactPair("Spica (Virgo)", "250 ly (Sidereal Fagan/Lahiri Ref)"),
            FactPair("Aldebaran (Tau)", "65 ly (Orange Giant K5III)"),
            FactPair("Fomalhaut (PsA)", "25 ly (Royal Star + Debris Disk)"),
        ],
        sources: &[
            "NASA Stars Overview — https://science.nasa.gov/universe/stars/",
            "ESA Gaia DR3 / Hipparcos Astrometric Catalog",
        ],
    },
    ArticleDef {
        slug: "kb://astronomy/ecliptic-declination-out-of-bounds",
        category: "astronomy",
        title: "Declination & Out-of-Bounds Limits (±23.44°)",
        subtitle: "Why Moon, Venus, Mars & Pluto climb past the Solar Solstice Tropics",
        symbol: "↕",
        astronomy: "Because the Sun travels strictly along the ecliptic plane (latitude β = 0°), solar declination never exceeds Earth's axial obliquity (±23°26' at the Tropics of Cancer and Capricorn). Planets and the Moon have non-zero orbital inclinations (Moon 5.15°, Venus 3.39°, Mercury 7.00°, Pluto 17.16°). Whenever a body reaches high positive or negative ecliptic latitude near 0° Cancer or 0° Capricorn, its north/south declination pushes past ±23°26' ('Out of Bounds')—producing the extreme ±28.6° Moon declinations of the 18.613-year Major Lunar Standstill (active 2024–2025).",
        astrology: "Used alongside parallels and contraparallels of declination (δ₁ ≈ ±δ₂) as three-dimensional spherical geometry supplements to flat 2D ecliptic longitudes.",
        preparation_notes: "Bodies flagged 'OUT OF BOUNDS' in PARABOLA's Chart View exhibit noticeably higher or lower local rise/set azimuth extremes on the Horizon Sky dome.",
        keywords: &[
            "Out of Bounds",
            "Declination",
            "Lunar Standstill",
            "Parallels",
            "Obliquity",
        ],
        related_slugs: &[
            "kb://bodies/moon",
            "kb://bodies/pluto",
            "kb://astronomy/equinoxes-solstices-precession",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/"),
        science_facts: &[
            FactPair("Solar Max Dec", "±23°26' (Earth Obliquity ε)"),
            FactPair("Moon Max Standstill", "±28°35' (when ☊ near 0° Ari)"),
            FactPair("Moon Minor Standstill", "±18°17' (when ☊ near 0° Lib)"),
            FactPair("Standstill Period", "18.613 years"),
            FactPair("Pluto Max Dec", "~±23°–24°+ (i = 17.16°)"),
        ],
        sources: &[
            "NASA Lunar Standstill & Ecliptic Geometry Notes",
            "IAU Spherical Astronomy Standards",
        ],
    },
    // ── LIFECYCLE RETURNS & MAJOR TRANSIT THRESHOLDS ──────────────────────────
    ArticleDef {
        slug: "kb://transits/saturn-return",
        category: "transits",
        title: "Saturn Return (♄ ☌ Natal ♄)",
        subtitle: "~29.46-year sidereal/tropical orbital period return",
        symbol: "♄",
        astronomy: "Saturn completes one heliocentric orbit in ~29.457 Julian years (~10,759 days). Because Earth overtakes Saturn roughly every 378 days, a Saturn Return commonly manifests as either a single clean direct transit or a three-pass retrograde sequence spanning 8 to 11 months. Approaching alerts fire at a 5° applying orb—roughly 3 to 6 months before first exact conjunction—when transiting Saturn enters the active return corridor.",
        astrology: "Historically studied around ~29.5, ~59, and ~88.5 years of age as Saturn returns to the ecliptic longitude it held at birth. Tradition treats it as a demanding passage: Saturn's significations of limits, duty, time and consequence come due, so what rests on shaky ground tends to show its cracks while what is sound is confirmed. It is time-limited (roughly a year across its passes) and is often remembered afterwards as the point where adult structure and self-respect took shape.",
        preparation_notes: "Audit where time, labor, and obligations are overextended. When Saturn enters the 5° applying pre-exact shadow ('about to begin'), document existing commitments before the first exact station clarifies what remains sustainable. People traditionally work with this period by simplifying, keeping promises small and real, asking for help early, and choosing one or two long-term commitments to build on. See kb://transits/challenging-periods for how PARABOLA frames hard periods.",
        keywords: &[
            "Saturn Return",
            "Age 29",
            "Age 59",
            "Age 88",
            "Maturation",
            "Boundaries",
            "Retrograde Passes",
        ],
        related_slugs: &[
            "kb://bodies/saturn",
            "kb://transits/saturn-opposition",
            "kb://transits/saturn-square",
            "kb://cycles/saturn-pluto",
            "kb://transits/challenging-periods",
        ],
        preset_query_key: Some("saturn_return_approaching"),
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA11141"),
        nasa_credit: Some("NASA / JPL-Caltech / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[
            FactPair("Orbital Period", "29.457 yrs (~10,759 d)"),
            FactPair("Mean Motion", "~12.22° per Earth year"),
            FactPair("Synodic Retrograde", "Every ~378.1 days (~138 d Rx)"),
        ],
        sources: &["NASA Saturn Fact Sheet — https://science.nasa.gov/saturn/"],
    },
    ArticleDef {
        slug: "kb://transits/saturn-opposition",
        category: "transits",
        title: "Saturn Opposition (♄ ☍ Natal ♄)",
        subtitle: "~14.7-year half-cycle culmination & polarity check",
        symbol: "♄",
        astronomy: "Occurs halfway between Saturn Returns (~14.5–15 years after birth or previous return) when transiting Saturn stands 180° opposite natal Saturn's ecliptic longitude, often involving up to three exact passes across retrograde motion.",
        astrology: "Illuminates outward results and relational counterweights to the foundations laid at the prior Saturn Return or birth. External pressures mirror whether chosen responsibilities match inner purpose. Traditionally it is felt as pressure from outside (other people, institutions, deadlines) asking you to account for your choices.",
        preparation_notes: "Compare current obligations against commitments started ~7 or ~14 years ago and renegotiate what has become unsustainable while you still have room to choose. The pressure eases as Saturn moves on, and what you rebalance now tends to hold.",
        keywords: &[
            "Saturn Opposition",
            "Half Return",
            "Age 14",
            "Age 44",
            "Accountability",
        ],
        related_slugs: &[
            "kb://transits/saturn-return",
            "kb://transits/saturn-square",
            "kb://aspects/opposition",
        ],
        preset_query_key: Some("saturn_opposition"),
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA11141"),
        nasa_credit: Some("NASA / JPL-Caltech / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[],
        sources: &["NASA Saturn Fact Sheet"],
    },
    ArticleDef {
        slug: "kb://transits/saturn-square",
        category: "transits",
        title: "Saturn Square (♄ □ Natal ♄)",
        subtitle: "Opening (~7.3y) & closing (~22.1y) quarter-cycle pivots",
        symbol: "♄",
        astronomy: "Occurs at ±90° (~7.3 years and ~22.1 years into the 29.46-year Saturn cycle) when Saturn forms an exact quadrature to its natal longitude.",
        astrology: "Acts as a structural stress test: the waxing square demands assertive action to build real form, while the waning square clears obsolete obligations ahead of the upcoming Saturn Return. It is traditionally uncomfortable, and the friction is informative: it shows where effort is needed.",
        preparation_notes: "Focus on bottleneck elimination and skill consolidation rather than sweeping overexpansion. Work on one stuck point at a time; the pressure peaks around the exact passes and then lifts.",
        keywords: &[
            "Saturn Square",
            "Crisis in Action",
            "Age 7",
            "Age 22",
            "Age 36",
            "Age 51",
        ],
        related_slugs: &[
            "kb://transits/saturn-return",
            "kb://transits/saturn-opposition",
            "kb://aspects/square",
        ],
        preset_query_key: Some("saturn_square"),
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA11141"),
        nasa_credit: Some("NASA / JPL-Caltech / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[],
        sources: &["NASA Saturn Fact Sheet"],
    },
    ArticleDef {
        slug: "kb://transits/challenging-periods",
        category: "transits",
        title: "Challenging Periods: How PARABOLA Frames Them",
        subtitle: "Honest about hard significations, framed around what you can do",
        symbol: "♄",
        astronomy: "Every timing technique PARABOLA uses (transits, returns, eclipses, stations, dashas, profections) measures a finite window: an orb that opens and closes, or a period with a start and an end date. Nothing in the sky stays exact forever.",
        astrology: "Tradition is clear that some configurations are hard: Saturn returns, squares and oppositions; Saturn, Mars, Rahu and Ketu dashas and sub-periods; Sade Sati; eclipses on natal points; combust, debilitated or stationing planets; malefics in the 6th, 8th or 12th. PARABOLA names these plainly instead of softening them away. It also follows the older teaching that a difficult significator shows where effort, discipline and attention are needed, not a fixed outcome: results depend on the whole chart, and the same Saturn that delays also builds. PARABOLA does not predict illness, accidents, money or legal outcomes, and it does not promise that everything will turn out fine.",
        preparation_notes: "When a hard period shows up: 1. Read what it traditionally signifies, in plain words. 2. Check its window: when it starts, peaks and ends. 3. Ask what it asks of you (patience, structure, honesty, rest, or a decision). 4. Pick one concrete step. 5. Talk it through with people you trust; for health, money or legal matters, consult a qualified professional.",
        keywords: &[
            "Challenging Periods",
            "Hard Aspects",
            "Malefics",
            "Saturn Return",
            "Sade Sati",
            "Dasha",
            "Eclipses",
        ],
        related_slugs: &[
            "kb://transits/saturn-return",
            "kb://transits/saturn-square",
            "kb://aspects/square",
            "kb://aspects/opposition",
            "kb://lunations/eclipses",
            "kb://traditions/vimshottari-dasha",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[
            "Vettius Valens — Anthologies",
            "Brihat Parashara Hora Shastra",
        ],
    },
    ArticleDef {
        slug: "kb://transits/jupiter-return",
        category: "transits",
        title: "Jupiter Return (♃ ☌ Natal ♃)",
        subtitle: "~11.86-year horizon, growth & publishing renewal cycle",
        symbol: "♃",
        astronomy: "Jupiter returns to its natal ecliptic degree roughly every 11.86 years (~4,332.6 days), frequently repeating exact passes across its ~121-day annual retrograde arc.",
        astrology: "Marks completion of one full Jovian revolution (~30°/year average progression across all twelve signs).",
        preparation_notes: "Inspect multi-pass retrograde timing using Timeline Scrubbing or Pattern Search.",
        keywords: &[
            "Jupiter Return",
            "Age 12",
            "Age 24",
            "Age 36",
            "Age 48",
            "Expansion",
        ],
        related_slugs: &[
            "kb://bodies/jupiter",
            "kb://cycles/great-conjunction",
            "kb://aspects/conjunction",
        ],
        preset_query_key: Some("jupiter_return"),
        image_asset: Some("assets/knowledge/nasa/jupiter.jpg"),
        nasa_id: Some("PIA22946"),
        nasa_credit: Some("NASA / JPL-Caltech / SwRI / MSSS / Kevin M. Gill"),
        nasa_url: Some("https://science.nasa.gov/jupiter/"),
        science_facts: &[
            FactPair("Orbital Period", "11.862 yrs (4,332.6 d)"),
            FactPair("Mean Speed", "~30.35° per year"),
        ],
        sources: &["NASA Jupiter Science — https://science.nasa.gov/jupiter/"],
    },
    ArticleDef {
        slug: "kb://transits/uranus-opposition",
        category: "transits",
        title: "Uranus Opposition (♅ ☍ Natal ♅)",
        subtitle: "~42-year half-orbit opposition across Uranus's 84.02-year path",
        symbol: "♅",
        astronomy: "Because Uranus orbits in ~84.02 years with noticeable orbital eccentricity (perihelion 1966 / aphelion 2009), the exact Uranus Opposition falls anywhere between ages ~38 and ~45 and typically executes 3 to 5 passes.",
        astrology: "Halfway cycle (~180° longitude difference) relative to birth position along Uranus's slow 84-year revolution. Often called the midlife transit, it is traditionally associated with restlessness, sudden change and a sharp wish for freedom. Met consciously it frees what was held back; met in reaction it can unsettle what you value.",
        preparation_notes: "Inspect exact multi-pass dates across consecutive ~155-day Uranian retrogrades. Make big changes on purpose and in steps, and talk them through with people you trust before acting.",
        keywords: &[
            "Uranus Opposition",
            "Midlife",
            "Age 42",
            "Individuation",
            "Awakening",
        ],
        related_slugs: &[
            "kb://bodies/uranus",
            "kb://transits/saturn-return",
            "kb://cycles/uranus-pluto",
            "kb://aspects/opposition",
        ],
        preset_query_key: Some("uranus_opposition"),
        image_asset: Some("assets/knowledge/nasa/uranus.jpg"),
        nasa_id: Some("PIA18182"),
        nasa_credit: Some("NASA / JPL-Caltech / Voyager 2"),
        nasa_url: Some("https://science.nasa.gov/uranus/"),
        science_facts: &[FactPair("Orbital Period", "84.02 yrs (~42 yr half-orbit)")],
        sources: &["NASA Uranus Science — https://science.nasa.gov/uranus/"],
    },
    ArticleDef {
        slug: "kb://transits/nodal-return",
        category: "transits",
        title: "Lunar Nodal Return (☊ ☌ Natal ☊)",
        subtitle: "~18.613-year draconic eclipse-axis & lunar standstill cycle",
        symbol: "☊",
        astronomy: "The Moon's orbital nodes regress along the ecliptic at ~19.35° per year, completing a full 360° draconic cycle every 18.613 years (~6,798.4 days). Both True Node (oscillating) and Mean Node are supported.",
        astrology: "Re-synchronizes lunar eclipse corridors with the birth nodal axis around ages 18.6, 37.2, 55.8, and 74.5.",
        preparation_notes: "Pay special attention to solar and lunar eclipses occurring within months of exact Nodal Return.",
        keywords: &["Nodal Return", "Age 18", "Age 37", "Age 56", "Eclipse Axis"],
        related_slugs: &[
            "kb://bodies/lunar-nodes",
            "kb://transits/nodal-reversal",
            "kb://lunations/eclipses",
        ],
        preset_query_key: Some("nodal_return"),
        image_asset: Some("assets/knowledge/nasa/solar_eclipse.jpg"),
        nasa_id: Some("AFRC2017-0233-009"),
        nasa_credit: Some("NASA / Carla Thomas (AFRC)"),
        nasa_url: Some("https://science.nasa.gov/moon/eclipses/"),
        science_facts: &[],
        sources: &["NASA Eclipse & Nodal Science"],
    },
    ArticleDef {
        slug: "kb://transits/nodal-reversal",
        category: "transits",
        title: "Inverse Nodal Return (☊ ☍ Natal ☊)",
        subtitle: "~9.3-year Nodal polarity & directional recalibration",
        symbol: "☋",
        astronomy: "Occurs halfway through the 18.61-year nodal cycle (~9.3 years), when transiting North Node aligns with natal South Node and vice versa.",
        astrology: "Occurs at half-draconic cycle (~9.3 years) when the Moon's ascending and descending ecliptic crossings invert relative to birth.",
        preparation_notes: "Inspect eclipse seasons coinciding near this 180° nodal inversion.",
        keywords: &[
            "Nodal Reversal",
            "Inverse Nodes",
            "Age 9",
            "Age 28",
            "Age 46",
        ],
        related_slugs: &[
            "kb://bodies/lunar-nodes",
            "kb://transits/nodal-return",
            "kb://lunations/eclipses",
        ],
        preset_query_key: Some("nodal_reversal"),
        image_asset: Some("assets/knowledge/nasa/lunar_eclipse.jpg"),
        nasa_id: Some("MAF_20250314_BloodMoonEclipse01"),
        nasa_credit: Some("NASA / Michoud Assembly Facility"),
        nasa_url: Some("https://science.nasa.gov/moon/eclipses/"),
        science_facts: &[],
        sources: &["NASA Eclipse & Nodal Science"],
    },
    ArticleDef {
        slug: "kb://transits/chiron-return",
        category: "transits",
        title: "Chiron Return (⚷ ☌ Natal ⚷)",
        subtitle: "~50.4-year eccentric Centaur orbital return",
        symbol: "⚷",
        astronomy: "Centaur Chiron follows a strongly eccentric orbit (50.42 years, perihelion inside Saturn's orbit, aphelion near Uranus), so the first Chiron Return arrives around age 49–51 depending on birth decade.",
        astrology: "Marks one complete revolution of 2060 Chiron back to its birth longitude.",
        preparation_notes: "Compare Chiron's variable orbital angular velocity between Aries (~2°/yr) and Libra (~20°/yr).",
        keywords: &["Chiron Return", "Age 50", "Centaur", "Eccentric Orbit"],
        related_slugs: &[
            "kb://bodies/chiron",
            "kb://transits/uranus-opposition",
            "kb://transits/saturn-return",
        ],
        preset_query_key: Some("chiron_return"),
        image_asset: Some("assets/knowledge/nasa/minor_body.jpg"),
        nasa_id: Some("PIA21906"),
        nasa_credit: Some("NASA / JPL-Caltech / Dawn"),
        nasa_url: Some("https://science.nasa.gov/solar-system/asteroids/"),
        science_facts: &[],
        sources: &["JPL Small-Body Database 2060 Chiron"],
    },
    ArticleDef {
        slug: "kb://transits/mars-return",
        category: "transits",
        title: "Mars Return (♂ ☌ Natal ♂)",
        subtitle: "~687-day (~1.88-year) sidereal/tropical revolution",
        symbol: "♂",
        astronomy: "Mars returns to its natal ecliptic degree roughly every 687 days—longer when retrograde overlaps the natal degree (every ~15–17 years).",
        astrology: "Completes one 687-day Martian orbit back to birth longitude.",
        preparation_notes: "Inspect Mars distance, apparent magnitude, and Areocentric season (L_s) in Chart View.",
        keywords: &["Mars Return", "687 Days", "2-Year Cycle"],
        related_slugs: &["kb://bodies/mars", "kb://aspects/conjunction"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/mars.jpg"),
        nasa_id: Some("PIA00407"),
        nasa_credit: Some("NASA / JPL-Caltech / MSSS"),
        nasa_url: Some("https://science.nasa.gov/mars/"),
        science_facts: &[],
        sources: &["NASA Mars Fact Sheet"],
    },
    ArticleDef {
        slug: "kb://transits/solar-return",
        category: "transits",
        title: "Solar Return (☉ ☌ Natal ☉)",
        subtitle: "Exact annual solar-longitude alignment (~365.242 days)",
        symbol: "☉",
        astronomy: "Computed to the exact arcsecond where apparent tropical (or chosen sidereal) Sun matches natal Solar longitude once per tropical/sidereal year.",
        astrology: "Annual solar return timestamp coinciding with birth solar longitude within ~±1 day due to leap-year calendar drift.",
        preparation_notes: "Compare the Solar Return chart with current outer-planet transits and Moon phase.",
        keywords: &["Solar Return", "Annual Chart", "Tropical Year"],
        related_slugs: &[
            "kb://bodies/sun",
            "kb://aspects/conjunction",
            "kb://lunations/new-moon",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/sun.jpg"),
        nasa_id: Some("PIA17669"),
        nasa_credit: Some("NASA / SDO / AIA"),
        nasa_url: Some("https://science.nasa.gov/sun/"),
        science_facts: &[],
        sources: &["NASA Sun Fact Sheet"],
    },
    ArticleDef {
        slug: "kb://transits/transits-to-varga-charts",
        category: "transits",
        title: "Transits to Varga (Divisional) Charts — Modern Practice",
        subtitle: "Projecting the moving sky onto D9 and D10; what is classical and what is modern",
        symbol: "◈",
        astronomy: "A divisional chart divides each 30° sign into equal arcs: nine navamsas of 3°20′ for D9, ten dashamshas of 3° for D10. PARABOLA takes each transiting graha's longitude at the chosen instant, subtracts the ayanamsa of that instant for sidereal charts, and maps the result into its divisional sign and degree. Ingress times are found by dense sampling across the scan window followed by bisection to about seven minutes, so retrograde entries are counted too.",
        astrology: "Classical gochara is counted from the natal Moon (Phaladeepika 26.1), and Phaladeepika 17 says a lord is judged by the Rasi or Navamsa it occupies. Reading a *transiting* graha's own divisional longitude and its house from the D9 or D10 lagna is a modern extension of those ideas, not a classical rule: P.V.R. Narasimha Rao explicitly treats divisional-longitude transits as research rather than received doctrine. The double-transit discipline — asking that the Rasi gochara and the current dasha agree before reading a divisional ingress — comes through K.N. Rao's lineage, where D9 lagna/7th contacts are examined for marriage timing and D10 lagna/10th contacts for career. PARABOLA gives only the geometry: the varga lagna, each graha's whole-sign house from it, conjunctions with the varga lagna and its lord, and exact ingresses into the D9 lagna/7th and D10 lagna/10th signs. Treat it as a secondary timing lens to corroborate, never a standalone prediction.",
        preparation_notes: "In a divisional chart, turn on the varga transits toggle to see the moving grahas on the outer ring with a one-line house readout from the varga lagna and conjunctions listed first. The 'Varga chart transit ingresses' alert category is off until switched on; it watches Sun, Mercury, Venus, Mars, Jupiter and Saturn, leaving out the Moon because it crosses a navamsa arc every three or four days and would mostly be noise. Confirm any ingress against natal-Moon gochara, the running dasha and the D1 chart before drawing conclusions. Varga lagna and divisional placements are birth-time sensitive: a few minutes can change them, so check the birth-time accuracy first.",
        keywords: &[
            "Varga Transits",
            "Navamsa Transits",
            "D9",
            "D10",
            "Gochara",
            "Divisional Chart",
            "Modern Practice",
        ],
        related_slugs: &[
            "kb://traditions/shodashavarga",
            "kb://transits/challenging-periods",
            "kb://traditions/vimshottari-dasha",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[
            "Mantreswara — Phaladeepika, ch. 26 (Gochara from the natal Moon) and ch. 17 (Rasi or Navamsa of a natal lord)",
            "P.V.R. Narasimha Rao — divisional-transit research notes (explicitly modern, not classical)",
            "K.N. Rao lineage — double-transit confirmation using D9 7th lord and D10 10th lord",
        ],
    },
    // ── ASPECT GEOMETRY ───────────────────────────────────────────────────────
    ArticleDef {
        slug: "kb://aspects/conjunction",
        category: "aspects",
        title: "Conjunction (0° • Syzygy)",
        subtitle: "Direct longitudinal fusion & cycle seed point",
        symbol: "☌",
        astronomy: "Two bodies share the same ecliptic longitude (|λ₁ − λ₂| ≈ 0°). Marks the synodic zero-point where a new planetary relationship begins.",
        astrology: "Fundamental alignment of shared ecliptic longitude; compare with ecliptic latitude β to see whether a true close appulse or occultation occurs.",
        preparation_notes: "Check which planet moves slower and check live elongation / phase metrics via `swe_pheno_ut`.",
        keywords: &["Conjunction", "0 deg", "Syzygy", "Cycle Seed"],
        related_slugs: &[
            "kb://astronomy/syzygy",
            "kb://cycles/great-conjunction",
            "kb://aspects/opposition",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/solar_eclipse.jpg"),
        nasa_id: Some("AFRC2017-0233-009"),
        nasa_credit: Some("NASA / Carla Thomas"),
        nasa_url: Some("https://science.nasa.gov/eclipses/"),
        science_facts: &[],
        sources: &["IAU Celestial Mechanics"],
    },
    ArticleDef {
        slug: "kb://aspects/semisextile",
        category: "aspects",
        title: "Semisextile (30° • Twelfth Harmonic)",
        subtitle: "360° / 12 longitudinal separation",
        symbol: "⚺",
        astronomy: "30° ecliptic separation (360° / 12)—one zodiac sign apart.",
        astrology: "Twelfth-harmonic angular separation.",
        preparation_notes: "Use tight orbs (1°–2°) for crisp timing.",
        keywords: &["Semisextile", "30 deg", "Minor Aspect", "12th Harmonic"],
        related_slugs: &["kb://aspects/quincunx", "kb://aspects/sextile"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/semisquare",
        category: "aspects",
        title: "Semisquare (45° • Eighth Harmonic)",
        subtitle: "360° / 8 octile angular separation",
        symbol: "∠",
        astronomy: "45° separation (360° / 8), bisecting the 90° square.",
        astrology: "Eighth-harmonic octile separation; a minor hard aspect of irritation and friction, milder than the square.",
        preparation_notes: "Effective with tight orbs (1.5°–2.5°). Read it as small, persistent friction worth addressing early.",
        keywords: &["Semisquare", "45 deg", "Octile", "8th Harmonic"],
        related_slugs: &["kb://aspects/sesquiquadrate", "kb://aspects/square"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/sextile",
        category: "aspects",
        title: "Sextile (60° • Sixth Harmonic)",
        subtitle: "360° / 6 hexagonal angular separation",
        symbol: "⚹",
        astronomy: "60° angular separation (360° / 6).",
        astrology: "Sixth-harmonic aspect.",
        preparation_notes: "Check whether the separation is applying (orb shrinking) or separating.",
        keywords: &["Sextile", "60 deg", "Hexagon", "6th Harmonic"],
        related_slugs: &["kb://aspects/trine", "kb://aspects/conjunction"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/quintile",
        category: "aspects",
        title: "Quintile (72° • Fifth Harmonic)",
        subtitle: "360° / 5 pentagonal angular separation",
        symbol: "Q",
        astronomy: "72° angular separation (360° / 5), matching Venus's 5-lobed synodic pentagram symmetry over 8 years.",
        astrology: "Fifth-harmonic pentagonal separation.",
        preparation_notes: "Evaluate with tight orbs (≤ 2°) in pattern clusters.",
        keywords: &["Quintile", "72 deg", "5th Harmonic"],
        related_slugs: &["kb://aspects/biquintile", "kb://aspects/custom-harmonic"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/square",
        category: "aspects",
        title: "Square (90° • Quadrature)",
        subtitle: "360° / 4 orthogonal separation (First/Last Quarter)",
        symbol: "□",
        astronomy: "90° quadrature (360° / 4), corresponding geometrically to First Quarter (dichotomy) and Last Quarter in a synodic phase cycle.",
        astrology: "Fourth-harmonic perpendicular aspect. Traditionally a hard aspect of friction and contrary aims; Hellenistic and medieval authors call it harsh, especially when a malefic is involved. Modern practice reads the same friction as the pressure that gets things built.",
        preparation_notes: "Distinguish waxing vs. waning phase and check which planet is retrograde. In a reading, name the conflict plainly, then ask what concrete action it is pushing for.",
        keywords: &["Square", "90 deg", "Quadrature", "4th Harmonic"],
        related_slugs: &[
            "kb://cycles/uranus-pluto",
            "kb://transits/saturn-square",
            "kb://transits/challenging-periods",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/trine",
        category: "aspects",
        title: "Trine (120° • Third Harmonic)",
        subtitle: "360° / 3 equilateral triangle separation",
        symbol: "△",
        astronomy: "120° separation (360° / 3), forming an equilateral triangle along the ecliptic.",
        astrology: "Third-harmonic aspect uniting signs 120° apart.",
        preparation_notes: "Inspect applying vs. separating orb trend.",
        keywords: &["Trine", "120 deg", "3rd Harmonic"],
        related_slugs: &["kb://aspects/sextile", "kb://cycles/pattern-resonance"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/sesquiquadrate",
        category: "aspects",
        title: "Sesquiquadrate (135° • Eighth Harmonic)",
        subtitle: "3 × 45° eighth-harmonic separation",
        symbol: "⚼",
        astronomy: "135° ecliptic separation (3 × 45°).",
        astrology: "Supplementary octile separation; a minor hard aspect of agitation, milder than the square.",
        preparation_notes: "Helpful with tight orbs inside broader transit windows. Treat it as a nudge to adjust, not a crisis.",
        keywords: &["Sesquiquadrate", "135 deg", "8th Harmonic"],
        related_slugs: &["kb://aspects/semisquare", "kb://aspects/square"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/biquintile",
        category: "aspects",
        title: "Biquintile (144° • Fifth Harmonic)",
        subtitle: "2 × 72° pentagonal star geometry",
        symbol: "bQ",
        astronomy: "144° separation (2 × 72°).",
        astrology: "Second-multiple fifth-harmonic aspect.",
        preparation_notes: "Use orbs of 1°–2° when scanning multi-century epochs.",
        keywords: &["Biquintile", "144 deg", "5th Harmonic"],
        related_slugs: &["kb://aspects/quintile", "kb://aspects/custom-harmonic"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/quincunx",
        category: "aspects",
        title: "Quincunx / Inconjunct (150°)",
        subtitle: "5-sign ecliptic separation (5 × 30°)",
        symbol: "⚻",
        astronomy: "150° separation (5 signs apart, 5/12 of the ecliptic circle).",
        astrology: "Non-Ptolemaic ecliptic separation. Classically the two signs are in aversion and do not see each other; modern practice reads the contact as awkwardness that calls for ongoing adjustment.",
        preparation_notes: "Use tight 1°–2.5° orbs. It rarely resolves by force; small, regular adjustments work better.",
        keywords: &["Quincunx", "Inconjunct", "150 deg"],
        related_slugs: &["kb://aspects/semisextile", "kb://aspects/opposition"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    ArticleDef {
        slug: "kb://aspects/opposition",
        category: "aspects",
        title: "Opposition (180° • Polarity & Outer Syzygy)",
        subtitle: "180° ecliptic elongation (Full phase for Sun–outer planets)",
        symbol: "☍",
        astronomy: "180° ecliptic elongation across complementary points (such as Full Moon and superior planet oppositions at closest Earth approach).",
        astrology: "Maximum angular separation in ecliptic longitude; superior planets always peak in brightness and retrograde near 180° solar opposition. In interpretation it is traditionally a hard aspect of polarity, showing tension between two people, needs or directions; it is usually worked with through awareness and negotiation rather than by picking a side.",
        preparation_notes: "Inspect live Earth-distance AU and apparent magnitude at opposition. In a reading, describe both ends fairly: the task is balance, not victory.",
        keywords: &["Opposition", "180 deg", "Syzygy", "Brightness Peak"],
        related_slugs: &[
            "kb://astronomy/syzygy",
            "kb://transits/saturn-opposition",
            "kb://lunations/full-moon",
            "kb://transits/challenging-periods",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/lunar_eclipse.jpg"),
        nasa_id: Some("MAF_20250314_BloodMoonEclipse01"),
        nasa_credit: Some("NASA / Michoud Assembly Facility"),
        nasa_url: Some("https://science.nasa.gov/moon/eclipses/"),
        science_facts: &[],
        sources: &["NASA Lunar & Planetary Opposition Reference"],
    },
    ArticleDef {
        slug: "kb://aspects/custom-harmonic",
        category: "aspects",
        title: "Custom Angle & Harmonic Pattern Queries",
        subtitle: "Arbitrary ecliptic separations across DE441",
        symbol: "∠*",
        astronomy: "PARABOLA's search engine evaluates arbitrary target angles (0°–180°) with customizable orbs across any pair of bodies or fixed chart degrees across 30,390 years of JPL DE441.",
        astrology: "Supports testing any harmonic division (360°/N) across the full deep-time ephemeris.",
        preparation_notes: "Combine multiple clauses with AND or OR, optionally separated by Moon phase.",
        keywords: &["Custom Aspect", "Harmonic", "All Time", "Pattern Search"],
        related_slugs: &["kb://cycles/pattern-resonance"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[],
        sources: &[],
    },
    // ── MOON PHASES & LUNATIONS ───────────────────────────────────────────────
    ArticleDef {
        slug: "kb://lunations/new-moon",
        category: "lunations",
        title: "New Moon Phase (337.5° – 22.5°)",
        subtitle: "Conjunction syzygy octant • 0%–4% illumination",
        symbol: "🌑",
        astronomy: "Moon-Sun ecliptic elongation within ±22.5° around 0° conjunction (~3.7 days centered on New Moon, out of the ~29.53-day synodic month). Produces maximum solar-lunar Spring Tides and (near a lunar node) solar eclipses.",
        astrology: "First of the eight observational lunar phase octants.",
        preparation_notes: "Use 'Separate by Moon Phases' to compare planetary transits across lunar octants.",
        keywords: &["New Moon", "Syzygy", "Lunation Octant 1"],
        related_slugs: &[
            "kb://astronomy/syzygy",
            "kb://lunations/full-moon",
            "kb://lunations/eclipses",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/solar_eclipse.jpg"),
        nasa_id: Some("AFRC2017-0233-009"),
        nasa_credit: Some("NASA / Carla Thomas"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide — https://science.nasa.gov/moon/moon-phases/"],
    },
    ArticleDef {
        slug: "kb://lunations/waxing-crescent",
        category: "lunations",
        title: "Waxing Crescent Phase (22.5° – 67.5°)",
        subtitle: "First emerging arc • 4%–31% illumination",
        symbol: "🌒",
        astronomy: "Moon leads the Sun by 22.5° to 67.5° in ecliptic longitude, appearing cleanly in the western evening sky shortly after sunset.",
        astrology: "Second lunar phase octant.",
        preparation_notes: "Look low above the western dusk horizon 1–4 evenings after New Moon.",
        keywords: &["Waxing Crescent", "Crescent Moon", "Lunation Octant 2"],
        related_slugs: &["kb://lunations/new-moon", "kb://lunations/first-quarter"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide"],
    },
    ArticleDef {
        slug: "kb://lunations/first-quarter",
        category: "lunations",
        title: "First Quarter Phase (67.5° – 112.5°)",
        subtitle: "Opening quadrature (Neap Tide) • ~50% illumination",
        symbol: "🌓",
        astronomy: "Moon is 67.5°–112.5° ahead of the Sun (opening 90° quadrature), where solar and lunar tides partially cancel into Neap Tides and crater shadow contrast peaks along the lunar central terminator.",
        astrology: "Third lunar phase octant.",
        preparation_notes: "Sharpest telescopic shadows along the Moon's central mountain chains.",
        keywords: &[
            "First Quarter",
            "Opening Square",
            "Neap Tide",
            "Lunation Octant 3",
        ],
        related_slugs: &["kb://lunations/waxing-crescent", "kb://aspects/square"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide"],
    },
    ArticleDef {
        slug: "kb://lunations/waxing-gibbous",
        category: "lunations",
        title: "Waxing Gibbous Phase (112.5° – 157.5°)",
        subtitle: "Between quadrature and opposition • 69%–96% illumination",
        symbol: "🌔",
        astronomy: "Moon stands 112.5° to 157.5° ahead of the Sun, high in the evening sky through midnight.",
        astrology: "Fourth lunar phase octant.",
        preparation_notes: "Visible from afternoon until the pre-dawn hours.",
        keywords: &["Waxing Gibbous", "Gibbous Moon", "Lunation Octant 4"],
        related_slugs: &["kb://lunations/first-quarter", "kb://lunations/full-moon"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide"],
    },
    ArticleDef {
        slug: "kb://lunations/full-moon",
        category: "lunations",
        title: "Full Moon Phase (157.5° – 202.5°)",
        subtitle: "180° opposition syzygy • 96%–100% illumination",
        symbol: "🌕",
        astronomy: "Moon-Sun elongation spans 157.5°–202.5° around exact 180° opposition; rises at sunset, transits near local midnight, and triggers Spring Tides and lunar eclipses when near a nodal crossing.",
        astrology: "Fifth lunar phase octant.",
        preparation_notes: "Compare perigee ('supermoon') vs apogee ('micromoon') angular sizes using `swe_nod_aps_ut`.",
        keywords: &["Full Moon", "Syzygy", "Opposition", "Lunation Octant 5"],
        related_slugs: &[
            "kb://astronomy/syzygy",
            "kb://astronomy/perigee-apogee-apsides",
            "kb://lunations/eclipses",
        ],
        preset_query_key: Some("full_moon_t_square"),
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[
            FactPair("Elongation Window", "157.5° – 202.5°"),
            FactPair("Brightness Peak", "Opposition Surge (~−12.7 mag)"),
        ],
        sources: &["NASA Moon Phases Guide — https://science.nasa.gov/moon/moon-phases/"],
    },
    ArticleDef {
        slug: "kb://lunations/waning-gibbous",
        category: "lunations",
        title: "Waning Gibbous (Disseminating) Phase (202.5° – 247.5°)",
        subtitle: "Post-opposition waning arc • 96%–69% illumination",
        symbol: "🌖",
        astronomy: "Moon trails 112.5°–157.5° behind the Sun (202.5°–247.5° forward elongation), rising several hours after sunset.",
        astrology: "Sixth lunar phase octant.",
        preparation_notes: "Inspect evening-to-morning sky shift across dark skies after midnight.",
        keywords: &["Waning Gibbous", "Disseminating", "Lunation Octant 6"],
        related_slugs: &["kb://lunations/full-moon", "kb://lunations/last-quarter"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide"],
    },
    ArticleDef {
        slug: "kb://lunations/last-quarter",
        category: "lunations",
        title: "Last Quarter (Third Quarter) Phase (247.5° – 292.5°)",
        subtitle: "Closing quadrature (Neap Tide) • ~50% illumination",
        symbol: "🌗",
        astronomy: "Moon stands 247.5°–292.5° ahead of the Sun (90° closing quadrature), rising near midnight and transiting near sunrise.",
        astrology: "Seventh lunar phase octant.",
        preparation_notes: "Often clearly visible in bright blue morning daylight high in the western sky.",
        keywords: &[
            "Last Quarter",
            "Third Quarter",
            "Neap Tide",
            "Lunation Octant 7",
        ],
        related_slugs: &[
            "kb://lunations/waning-gibbous",
            "kb://lunations/waning-crescent",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide"],
    },
    ArticleDef {
        slug: "kb://lunations/waning-crescent",
        category: "lunations",
        title: "Waning Crescent (Balsamic) Phase (292.5° – 337.5°)",
        subtitle: "Pre-conjunction morning crescent • 31%–4% illumination",
        symbol: "🌘",
        astronomy: "Final octant (292.5°–337.5° forward elongation) visible in the eastern dawn sky just prior to the next New Moon syzygy.",
        astrology: "Eighth lunar phase octant.",
        preparation_notes: "Earthshine dimly illuminates the dark lunar hemisphere just before sunrise.",
        keywords: &[
            "Waning Crescent",
            "Balsamic",
            "Earthshine",
            "Lunation Octant 8",
        ],
        related_slugs: &["kb://lunations/last-quarter", "kb://lunations/new-moon"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / GSFC / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/moon-phases/"),
        science_facts: &[],
        sources: &["NASA Moon Phases Guide"],
    },
    ArticleDef {
        slug: "kb://lunations/eclipses",
        category: "lunations",
        title: "Solar & Lunar Eclipses (Nodal Syzygies)",
        subtitle: "Ecliptic-latitude alignment within ±1.5° lunar latitude",
        symbol: "🌑",
        astronomy: "Occurs when New or Full Moon takes place sufficiently close to the Moon's orbital nodes (eclipse limit reflected in low geocentric ecliptic latitude). Total vs annular solar eclipses depend directly on whether the Moon lies near Perigee or Apogee.",
        astrology: "Occurs exclusively at syzygies tightly aligned to the nodal axis. Eclipses were traditionally feared as omens; an eclipse on a natal planet or angle is read as a turning point that can unsettle the matters it touches, often over the following months. PARABOLA treats it as a time to observe and let things surface, not as a prediction of events.",
        preparation_notes: "Toggle 'Eclipse Only' in pattern search to isolate nodal syzygies. When an eclipse falls on a natal planet or angle, note what is shifting and give big decisions a little more time.",
        keywords: &[
            "Solar Eclipse",
            "Lunar Eclipse",
            "Syzygy",
            "Nodes",
            "Perigee",
        ],
        related_slugs: &[
            "kb://astronomy/syzygy",
            "kb://astronomy/perigee-apogee-apsides",
            "kb://transits/nodal-return",
            "kb://transits/challenging-periods",
            "kb://stargazing/eclipses",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/lunar_eclipse.jpg"),
        nasa_id: Some("MAF_20250314_BloodMoonEclipse01"),
        nasa_credit: Some("NASA / Michoud Assembly Facility"),
        nasa_url: Some("https://science.nasa.gov/eclipses/"),
        science_facts: &[],
        sources: &["NASA Eclipse Portal — https://science.nasa.gov/eclipses/"],
    },
    // ── MUNDANE SYNODIC CYCLES & PATTERN RESONANCE ────────────────────────────
    ArticleDef {
        slug: "kb://cycles/great-conjunction",
        category: "cycles",
        title: "Great Conjunction (♃ ☌ ♄)",
        subtitle: "~19.86-year Jupiter–Saturn synodic conjunction cycle",
        symbol: "♃☌♄",
        astronomy: "Jupiter overtakes Saturn roughly every 19.859 years (~7,253.5 days), stepping ~243° around the zodiac so successive conjunctions stay in one triplicity/element for ~200 years (such as the ultra-close 6-arcminute Dec 21, 2020 Aquarius conjunction).",
        astrology: "Historical chronological benchmark tracked since Babylonian, Hellenistic, Persian, and Medieval astronomy (Māshā'allāh, Abū Ma'shar).",
        preparation_notes: "Scan across all 30,390 years of DE441 to inspect complete ~800-year triplicity shifts.",
        keywords: &[
            "Great Conjunction",
            "Chronocrator",
            "20 Years",
            "Aquarius 2020",
        ],
        related_slugs: &[
            "kb://bodies/jupiter",
            "kb://bodies/saturn",
            "kb://cycles/outer-triple",
            "kb://traditions/barbault-cyclic-index",
        ],
        preset_query_key: Some("great_conjunction"),
        image_asset: Some("assets/knowledge/nasa/jupiter.jpg"),
        nasa_id: Some("PIA22946"),
        nasa_credit: Some("NASA / JPL-Caltech / SwRI / MSSS"),
        nasa_url: Some("https://science.nasa.gov/jupiter/"),
        science_facts: &[
            FactPair("Synodic Period", "19.859 yrs (7,253.5 d)"),
            FactPair("2020 Separation", "0.10° (~6.1 arcminutes)"),
        ],
        sources: &["NASA Great Conjunction Astronomy Overview"],
    },
    ArticleDef {
        slug: "kb://cycles/saturn-pluto",
        category: "cycles",
        title: "Saturn–Pluto Synodic Cycle (♄ ☌ ♇)",
        subtitle: "~33–38 year synodic conjunction cycle",
        symbol: "♄☌♇",
        astronomy: "Variable 32–38 year synodic period due to Pluto's eccentric inclination (1914–1915, 1947, 1982, 2020, 2053–2054), spending several months within tight orb.",
        astrology: "Tracked across modern secular chronologies.",
        preparation_notes: "Enable 'Separate by Moon Phases' on Saturn ☌ Pluto windows in Pattern Search.",
        keywords: &["Saturn-Pluto", "1982", "2020", "2053"],
        related_slugs: &["kb://transits/saturn-return", "kb://cycles/uranus-pluto"],
        preset_query_key: Some("saturn_pluto_conjunction"),
        image_asset: Some("assets/knowledge/nasa/pluto.jpg"),
        nasa_id: Some("PIA19952"),
        nasa_credit: Some("NASA / JHUAPL / SwRI / New Horizons"),
        nasa_url: Some("https://science.nasa.gov/dwarf-planets/pluto/"),
        science_facts: &[],
        sources: &["JPL DE441 Ephemeris"],
    },
    ArticleDef {
        slug: "kb://cycles/uranus-pluto",
        category: "cycles",
        title: "Uranus–Pluto Cycle (♅–♇)",
        subtitle: "~127-year synodic arc (1965–1966 ☌, 2012–2015 □)",
        symbol: "♅□♇",
        astronomy: "Mean synodic period ~126.9 years, shifting dramatically between ~111 and ~140 years because of Pluto's perihelion/aphelion asymmetry (e.g. ~1965–66 conjunction vs. 2012–2015 opening square).",
        astrology: "Long-baseline planetary alignment tracked across modern centuries.",
        preparation_notes: "Use all-time pattern search across DE441 to inspect historical recurrence.",
        keywords: &["Uranus-Pluto", "1965", "2012", "127 Years"],
        related_slugs: &[
            "kb://transits/uranus-opposition",
            "kb://cycles/saturn-pluto",
        ],
        preset_query_key: Some("uranus_pluto_square"),
        image_asset: Some("assets/knowledge/nasa/uranus.jpg"),
        nasa_id: Some("PIA18182"),
        nasa_credit: Some("NASA / JPL-Caltech / Voyager 2"),
        nasa_url: Some("https://science.nasa.gov/uranus/"),
        science_facts: &[],
        sources: &["JPL DE441 Ephemeris"],
    },
    ArticleDef {
        slug: "kb://cycles/outer-triple",
        category: "cycles",
        title: "Outer Planet Triple Conjunctions (♅–♆–♇)",
        subtitle: "Multi-century Uranus, Neptune & Pluto clustering across DE441",
        symbol: "♅☌♆☌♇",
        astronomy: "Neptune and Pluto resonate in a ~492-year conjunction cycle (~576 BCE, ~1398 BCE, 1891–1892 CE); Uranus joins ~every 1,500–3,000+ years inside broad orbs across the 30,390-year DE441 span (-13,200 BCE to +17,191 CE).",
        astrology: "Multi-millennial outer planetary clustering tracked over DE441.",
        preparation_notes: "Search with 5°–12° orbs across full DE441 horizon.",
        keywords: &["Outer Triple", "Uranus Neptune Pluto", "Deep Time", "DE441"],
        related_slugs: &[
            "kb://cycles/great-conjunction",
            "kb://cycles/pattern-resonance",
        ],
        preset_query_key: Some("outer_triple_conjunction"),
        image_asset: Some("assets/knowledge/nasa/neptune.jpg"),
        nasa_id: Some("PIA01492"),
        nasa_credit: Some("NASA / JPL / Voyager 2"),
        nasa_url: Some("https://science.nasa.gov/neptune/"),
        science_facts: &[],
        sources: &["JPL DE441 Outer-Planet Dynamics"],
    },
    ArticleDef {
        slug: "kb://cycles/pattern-resonance",
        category: "cycles",
        title: "Cross-Epoch Pattern Resonance & Similarity Matching",
        subtitle: "Discovering structurally analogous skies across 30,390 years of DE441",
        symbol: "◈",
        astronomy: "Extract a chart's active planetary aspect geometry (sky-to-sky or relative to natal longitudes) via `extract_chart_pattern` and scan DE441 with `find_celestial_patterns` for past or future echoes.",
        astrology: "Locates exact or tight-orb recurrences of arbitrary angular combinations and monitors approaching returns.",
        preparation_notes: "Open Chart View -> PATTERN SEARCH or tap 'Match Chart's Sky Pattern'.",
        keywords: &[
            "Pattern Resonance",
            "Historical Twins",
            "Alerts",
            "Push Notifications",
        ],
        related_slugs: &[
            "kb://transits/saturn-return",
            "kb://cycles/great-conjunction",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/galactic_center.jpg"),
        nasa_id: Some("PIA12348"),
        nasa_credit: Some("NASA / JPL-Caltech / ESA / CXC / STScI"),
        nasa_url: Some("https://images.nasa.gov/details-PIA12348"),
        science_facts: &[],
        sources: &["JPL DE441 Ephemeris Search Engine"],
    },
    // ── TRADITION TERMINOLOGY & FRAMEWORK REFERENCES ──────────────────────────
    ArticleDef {
        slug: "kb://traditions/sect-hairesis",
        category: "traditions",
        title: "Sect (Hairesis • Diurnal & Nocturnal Alignment)",
        subtitle: "Solar hemisphere partitioning across Hellenistic & Medieval traditions",
        symbol: "☀☽",
        astronomy: "A purely horizon-based astronomical classification: when the Sun stands above the local astronomical horizon (altitude > 0°, Houses 7–12), the chart is diurnal; when below the horizon (Houses 1–6), it is nocturnal.",
        astrology: "Hellenistic authors (Dorotheus, Vettius Valens, Paulus Alexandrinus) pair Jupiter/Saturn/Sun with the diurnal team and Venus/Mars/Moon with the nocturnal team, evaluating relative hemisphere placement and hayz.",
        preparation_notes: "Toggle Diurnal vs. Nocturnal chart metrics natively inside Chart View and Time Scrubber.",
        keywords: &[
            "Sect",
            "Hairesis",
            "Diurnal",
            "Nocturnal",
            "Hayz",
            "Hellenistic",
            "Medieval",
        ],
        related_slugs: &[
            "kb://bodies/sun",
            "kb://bodies/moon",
            "kb://traditions/essential-dignities-receptions",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/solar_eclipse.jpg"),
        nasa_id: Some("AFRC2017-0233-009"),
        nasa_credit: Some("NASA / Carla Thomas"),
        nasa_url: Some("https://science.nasa.gov/sun/"),
        science_facts: &[
            FactPair("Geometric Threshold", "Solar Horizon Crossing (DSC / ASC)"),
            FactPair("Primary Era", "1st–7th c. CE Alexandria & Late Antiquity"),
        ],
        sources: &[
            "Claudius Ptolemy — Tetrabiblos Book I",
            "Vettius Valens — Anthologies",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/thema-mundi",
        category: "traditions",
        title: "Thema Mundi (Birth Chart of the World)",
        subtitle: "The teaching chart behind the sign rulerships and the nature of the aspects",
        symbol: "♋",
        astronomy: "A symbolic chart, not an observed sky: Cancer rises, Aries culminates, and the seven visible planets stand at 15° of seven consecutive signs from Cancer to Capricorn. The sequence follows real motion. Mercury stays within about 28° of the Sun and Venus within about 47°, so they take the first and second signs after the Sun, followed by Mars, Jupiter and Saturn in order of distance. At the exact degrees the chart is impossible: Mercury would be 30° and Venus 60° from the Sun.",
        astrology: "Every planet is in a sign it rules: Moon in Cancer, Sun in Leo, Mercury in Virgo, Venus in Libra, Mars in Scorpio, Jupiter in Sagittarius, Saturn in Capricorn. Mirroring the order on the Moon's side gives the second homes: Mercury in Gemini, Venus in Taurus, Mars in Aries, Jupiter in Pisces, Saturn in Aquarius. Measured from the signs of the Sun and Moon, Venus's signs are in sextile, Mars's in square, Jupiter's in trine and Saturn's in opposition, which is one explanation of why those aspects are read as friendly or difficult.",
        preparation_notes: "In the diagram, the large glyphs are the seven planets of the chart and the faint ones are their second homes. The lines show the aspects from the Sun to Venus, Mars and Jupiter, and from the Moon to Saturn; Mercury, next to the Sun, has none. To compare a nativity with it, count how many of the seven traditional planets are in a sign they rule.",
        keywords: &[
            "Thema Mundi",
            "Birth Chart of the World",
            "Nativity of the Cosmos",
            "Domicile",
            "Rulership",
            "Aspects",
            "Cancer Rising",
            "Firmicus Maternus",
            "Nechepso",
            "Petosiris",
            "Hellenistic",
        ],
        related_slugs: &[
            "kb://traditions/essential-dignities-receptions",
            "kb://traditions/sect-hairesis",
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://signs/cancer",
            "kb://signs/leo",
            "kb://aspects/sextile",
            "kb://aspects/square",
            "kb://aspects/trine",
            "kb://aspects/opposition",
        ],
        preset_query_key: None,
        image_asset: None, // the app draws the chart itself (thema_mundi_diagram.dart)
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Ascendant", "15° Cancer (Firmicus)"),
            FactPair("Midheaven Sign", "Aries"),
            FactPair("Greatest Elongation", "Mercury ≈ 28° • Venus ≈ 47°"),
        ],
        sources: &[
            "Julius Firmicus Maternus — Mathesis, Book III.1",
            "Macrobius — Commentary on the Dream of Scipio, I.21",
            "Paulus Alexandrinus — Introduction, ch. 37",
            "Claudius Ptolemy — Tetrabiblos, Book I (Houses of the Planets)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/zodiacal-releasing",
        category: "traditions",
        title: "Zodiacal Releasing (Aphesis from the Lots)",
        subtitle: "Discrete Hellenistic planetary-year chaptering derived from Lot longitudes",
        symbol: "℧",
        astronomy: "Maps fixed minor planetary period integer lengths (Sun 19, Moon 25, Mercury 20, Venus 8, Mars 15, Jupiter 12, Saturn 30) around the ecliptic sequentially across consecutive 30° signs using 360-day or solar-year scaling.",
        astrology: "Described in Book IV of Vettius Valens's Anthologies (Aphesis): partitions timelines into hierarchical Levels 1–4 starting from Lot of Fortune, Lot of Spirit, or Eros, flagging Loosing of the Bond sign shifts.",
        preparation_notes: "Dedicated multi-level calculator available inside Chart View -> Techniques -> ZR.",
        keywords: &[
            "Zodiacal Releasing",
            "Aphesis",
            "Valens",
            "Lot of Fortune",
            "Lot of Spirit",
            "Hellenistic",
        ],
        related_slugs: &[
            "kb://traditions/sect-hairesis",
            "kb://cycles/pattern-resonance",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/deep_sky.jpg"),
        nasa_id: Some("STScI-J22021a"),
        nasa_credit: Some("NASA, ESA, CSA, STScI"),
        nasa_url: Some("https://science.nasa.gov/mission/webb/"),
        science_facts: &[
            FactPair("Period Scale", "12 Sign Dwellings • Minor Planetary Years"),
            FactPair(
                "Primary Text",
                "Vettius Valens Anthologies, Book IV (~150 CE)",
            ),
        ],
        sources: &["Vettius Valens — Anthologies (Book IV, Kroll Ed.)"],
    },
    ArticleDef {
        slug: "kb://traditions/nakshatras-lunar-mansions",
        category: "traditions",
        title: "Nakshatras (27 Sidereal Lunar Mansions)",
        subtitle: "13°20′ equal sidereal arcs synchronized with the Moon's 27.32-day orbit",
        symbol: "ॐ",
        astronomy: "The Moon takes 27.32166 days to complete one 360° sidereal circuit against distant stars, stepping ~13°10′–13°20′ per day. Dividing 360° by 27 yields exact 13°20′ sectors (108 Padas of 3°20′ each).",
        astrology: "Core structural coordinate grid of Vedic Jyotisha alongside Navamsha (D-9 harmonic subdivision) and Vimshottari 120-year planetary dasha sequences keyed to lunar sidereal arc.",
        preparation_notes: "Pair with Lahiri Chitrapaksha, True Citra, or Pushya Paksha inside PARABOLA's Sidereal Observatory.",
        keywords: &[
            "Nakshatra",
            "Lunar Mansions",
            "Jyotisha",
            "Vedic",
            "13°20'",
            "Pada",
            "Chandra",
        ],
        related_slugs: &[
            "kb://mansions/overview",
            "kb://bodies/moon",
            "kb://traditions/ayanamsa-sidereal-zodiac",
            "kb://traditions/vimshottari-dasha",
            "kb://traditions/vedic-square-charts",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / Goddard Space Flight Center / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/"),
        science_facts: &[
            FactPair("Division Width", "13°20′ per Nakshatra (360° / 27)"),
            FactPair(
                "Quad Subdivision",
                "4 Padas × 3°20′ (1/9th sign = Navamsha)",
            ),
        ],
        sources: &[
            "Surya Siddhanta / Vedanga Jyotisha",
            "IAU Sidereal Month Parameters",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/ayanamsa-sidereal-zodiac",
        category: "traditions",
        title: "Ayanamsa & Precessional Sidereal Reference Frames",
        subtitle: "Angular offset (Δλ ≈ 24° in 2026) between Vernal Equinox and Fixed-Star Origins",
        symbol: "Υ⋆",
        astronomy: "Lunisolar axial precession moves the Earth's vernal equinox point retrograde along the ecliptic at ~50.29″ per year (1° per ~71.6 years). The Ayanamsa is the instantaneous ecliptic longitude difference between 0° Tropical Aries and a chosen stellar zero-point.",
        astrology: "Vedic Jyotisha and Sidereal Western systems anchor 0° Mesha/Aries relative to reference stars like Spica at 180° (Chitrapaksha / True Citra), Aldebaran at 15° Taurus (Fagan–Bradley), or Zeta Piscium (Revati).",
        preparation_notes: "Laminar One natively supports 40+ ayanamsha models plus custom epoch zero-points.",
        keywords: &[
            "Ayanamsa",
            "Sidereal",
            "Precession",
            "Lahiri",
            "Fagan-Bradley",
            "Spica",
            "Vedic",
        ],
        related_slugs: &[
            "kb://astronomy/equinoxes-solstices-precession",
            "kb://astronomy/fixed-stars-and-proper-motion",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/earth.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e002131"),
        nasa_credit: Some("NASA / DSCOVR EPIC"),
        nasa_url: Some("https://science.nasa.gov/earth/"),
        science_facts: &[
            FactPair(
                "Precession Rate",
                "~50.29″ / Julian Year (~25,772 yr circle)",
            ),
            FactPair("2026 Spica Anchor", "~24°13′ Lahiri Chitrapaksha"),
        ],
        sources: &["Sidereal Reference Tables", "IAU P03 Precession Model"],
    },
    ArticleDef {
        slug: "kb://traditions/uranian-midpoints-90-dial",
        category: "traditions",
        title: "Uranian Midpoints, Planetary Pictures & 90° Harmonics",
        subtitle: "4th-harmonic (modulus 90°) equidistant symmetries & Cosmobiology axes",
        symbol: "⌖",
        astronomy: "Maps every longitude λ onto λ mod 90° (folding Cardinal 0°, Fixed 30°, and Mutable 60° degrees atop one ring) so conjunctions (0°), squares (90°), oppositions (180°), and 45°/135° octile aspects align visually along a single pointer.",
        astrology: "Introduced by Alfred Witte's Hamburg School and Reinhold Ebertin's Cosmobiology: evaluates symmetric midpoints M(A,B) = (A+B)/2 (±180°) and four-body equations A + B − C − D = 0 mod 90°.",
        preparation_notes: "Search arbitrary octile/harmonic symmetries cleanly via Pattern Search -> Harmonics.",
        keywords: &[
            "Uranian",
            "Cosmobiology",
            "Midpoints",
            "90 Dial",
            "Hamburg School",
            "Harmonic 4",
            "Planetary Pictures",
        ],
        related_slugs: &[
            "kb://aspects/square",
            "kb://aspects/semisquare",
            "kb://aspects/sesquiquadrate",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/uranus.jpg"),
        nasa_id: Some("PIA18182"),
        nasa_credit: Some("NASA / JPL-Caltech"),
        nasa_url: Some("https://science.nasa.gov/uranus/"),
        science_facts: &[
            FactPair("Modulus Ring", "λ mod 90° (4th Harmonic Projection)"),
            FactPair("Symmetric Axis", "(λ₁ + λ₂) / 2 mod 180° Midpoint Formula"),
        ],
        sources: &[
            "Witte, Regelwerk für Planetenbilder (1928)",
            "Ebertin, Combination of Stellar Influences",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/essential-dignities-receptions",
        category: "traditions",
        title: "Essential Dignities, Bounds & Mutual Receptions",
        subtitle: "5-tier zodiacal dispositor taxonomy across Hellenistic & Medieval charts",
        symbol: "⚜",
        astronomy: "Partitions each 30° zodiacal sign into nested degree intervals (five unequal Ptolemaic/Egyptian Bounds, three 10° Decans/Faces) indexed deterministically to the seven classical Chaldean/geocentric-speed bodies.",
        astrology: "Classical texts by Ptolemy, Dorotheus, Mashallah, Bonatti, and William Lilly track Domicile, Exaltation, Triplicity, Bound (Term), and Decan rulership links alongside reciprocal Reception networks.",
        preparation_notes: "Use Case Notes & Custom Knowledge Entries to record preferred Egyptian vs. Ptolemaic term tables.",
        keywords: &[
            "Dignities",
            "Bounds",
            "Terms",
            "Triplicity",
            "Reception",
            "Domicile",
            "Medieval",
            "Hellenistic",
        ],
        related_slugs: &[
            "kb://traditions/thema-mundi",
            "kb://traditions/decans-faces",
            "kb://traditions/sect-hairesis",
            "kb://bodies/saturn",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/jupiter.jpg"),
        nasa_id: Some("PIA22946"),
        nasa_credit: Some("NASA / JPL-Caltech / SwRI / MSSS"),
        nasa_url: Some("https://science.nasa.gov/jupiter/"),
        science_facts: &[
            FactPair(
                "Sign Partitions",
                "30° Sign = 3 Decans (10°) = 5 Asymmetric Bounds",
            ),
            FactPair(
                "Classical Planets",
                "7 Naked-Eye Wandering Bodies (Luminaries + 5)",
            ),
        ],
        sources: &[
            "William Lilly — Christian Astrology (1647)",
            "Ptolemy — Tetrabiblos Book I",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/outer-planet-epochs",
        category: "traditions",
        title: "Telescopic Outer-Planet & Centaur Epochs",
        subtitle: "Historical discovery timeline & heliocentric resonances of post-1781 bodies",
        symbol: "♅♆♇",
        astronomy: "Reflects the observational leap after Herschel's telescope (Uranus 1781, Pallas/Ceres 1801, Neptune 1846, Pluto 1930, Chiron 1977) expanding tracked solar system periods from Saturn's 29.5 years out to 248 years.",
        astrology: "Modern & Mundane astrological frameworks study slow outer synodic cycles (Uranus–Pluto ~115–143y, Neptune–Pluto ~492y, Chiron–Uranus crosses) alongside generational sign ingresses tracked across DE441.",
        preparation_notes: "Query multi-century outer alignments instantaneously via Pattern Search & Deep-Time Scrubber.",
        keywords: &[
            "Modern",
            "Mundane",
            "Outer Planets",
            "Uranus",
            "Neptune",
            "Pluto",
            "Chiron",
        ],
        related_slugs: &[
            "kb://cycles/uranus-pluto",
            "kb://cycles/outer-triple",
            "kb://bodies/chiron",
        ],
        preset_query_key: Some("outer_triple_conjunction"),
        image_asset: Some("assets/knowledge/nasa/neptune.jpg"),
        nasa_id: Some("PIA01492"),
        nasa_credit: Some("NASA / JPL / Voyager 2"),
        nasa_url: Some("https://science.nasa.gov/neptune/"),
        science_facts: &[
            FactPair("Discovery Span", "1781 (Uranus) -> 1977 (2060 Chiron)"),
            FactPair("Orbital Band", "50.7 yrs (Chiron) – 247.9 yrs (Pluto)"),
        ],
        sources: &["JPL Solar System Dynamics", "IAU Minor Planet Center"],
    },
    ArticleDef {
        slug: "kb://traditions/annual-profections",
        category: "traditions",
        title: "Annual Profections (12-Year Time-Lord Wheel)",
        subtitle: "Year-by-year whole-sign house activation (Age mod 12 + 1) & Lord of the Year",
        symbol: "🕛",
        astronomy: "Synchronizes the tropical year (~365.2422 days) onto a discrete 12-step harmonic wheel advancing one 30° house per completed birthday (1 full cycle every 12.00 years) and one 30° sign per ~30.44-day Solar Return month.",
        astrology: "Foundational Hellenistic & Persian time-lord method (Dorotheus, Vettius Valens, Paulus Alexandrinus, Abu Ma'shar). From birth until the 1st birthday (Age 0) the 1st House is profected; Age 1 activates the 2nd House, repeating every 12 years (Ages 12, 24, 36, 48, 60, 72, 84, 96, 108, 120 return to the 1st House). The traditional domicile ruler of the profected sign becomes Lord of the Year.",
        preparation_notes: "Check the natal condition of the Lord of the Year, planets occupying the profected whole-sign house, Solar Return placements, and transits made by or to that Time Lord throughout the year.",
        keywords: &[
            "Profections",
            "Annual Profections",
            "Lord of the Year",
            "Time Lord",
            "Valens",
            "Whole Sign",
            "Muntha",
        ],
        related_slugs: &[
            "kb://years/age-0",
            "kb://years/age-12",
            "kb://years/age-29",
            "kb://traditions/firdaria-time-lords",
            "kb://traditions/sect-hairesis",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/earth.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e002131"),
        nasa_credit: Some("NASA / DSCOVR EPIC"),
        nasa_url: Some("https://science.nasa.gov/earth/"),
        science_facts: &[
            FactPair("Cycle Cadence", "12 Years per Complete 360° House Circuit"),
            FactPair("Annual Formula", "House = (Completed Age mod 12) + 1"),
            FactPair("Monthly Cadence", "~30.437 Days per Profected Sign"),
        ],
        sources: &[
            "Vettius Valens — Anthologies Book IV",
            "Paulus Alexandrinus — Introductory Matters",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/firdaria-time-lords",
        category: "traditions",
        title: "Firdaria (75-Year Sect Planetary Chronokrator Cycle)",
        subtitle: "Medieval Persian diurnal/nocturnal planetary chapters & 7-fold Chaldean sub-periods",
        symbol: "⏳",
        astronomy: "Subdivides a 75-year human lifespan arc across the 7 naked-eye geocentric Chaldean spheres ordered by synodic/orbital period (Saturn, Jupiter, Mars, Sun, Venus, Mercury, Moon) plus the 2 lunar nodes totaling 75 Julian years.",
        astrology: "Transmitted via Abu Ma'shar and Al-Biruni: Diurnal (day) charts follow Sun (10y) -> Venus (8y) -> Mercury (13y) -> Moon (9y) -> Saturn (11y) -> Jupiter (12y) -> Mars (7y) -> North Node (3y) -> South Node (2y). Nocturnal (night) charts open with the Nocturnal Sect Luminary: Moon (9y) -> Saturn (11y) -> Jupiter (12y) -> Mars (7y) -> Sun (10y) -> Venus (8y) -> Mercury (13y) -> North Node (3y) -> South Node (2y). Each planetary major period divides evenly into 7 Chaldean sub-periods starting with the Major Lord; nodes carry no sub-lords.",
        preparation_notes: "Verify Solar altitude relative to the horizon at birth to establish Day vs. Night sect before reading Firdaria chapters; note Guido Bonatti's nocturnal variant places the Lunar Nodes directly after Mars (Ages 39–44).",
        keywords: &[
            "Firdaria",
            "Alfridaria",
            "Time Lords",
            "Sect",
            "Day Chart",
            "Night Chart",
            "Chaldean Order",
            "Abu Mashar",
        ],
        related_slugs: &[
            "kb://traditions/sect-hairesis",
            "kb://traditions/annual-profections",
            "kb://years/age-29",
            "kb://years/age-75",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA11141"),
        nasa_credit: Some("NASA / JPL-Caltech / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[
            FactPair("Full Cycle Span", "75.0 Years (repeats at Age 75)"),
            FactPair(
                "Planetary Lengths",
                "☉10 • ☽9 • ☿13 • ♀8 • ♂7 • ♃12 • ♄11 • ☊3 • ☋2",
            ),
            FactPair(
                "Sub-Period Ratio",
                "7 Equal Segments of L / 7 Years in Chaldean Order",
            ),
        ],
        sources: &[
            "Al-Biruni — Elements of the Art of Astrology",
            "Abu Ma'shar — On Solar Revolutions",
            "Guido Bonatti — Liber Astronomiae",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/decans-faces",
        category: "traditions",
        title: "Decans (Faces / 10° Sign Subdivisions)",
        subtitle: "How each 30° sign divides into three 10° decans — Chaldean & Triplicity rulers",
        symbol: "◰",
        astronomy: "Historically rooted in the 36 Egyptian decanal star groups whose heliacal risings marked 10-day calendar hours across the night sky, dividing the 360° ecliptic cleanly into thirty-six uniform 10° sectors (0°–9°, 10°–19°, and 20°–29° inside each sign).",
        astrology: "Each 30° sign contains three 10° Decans (also called Faces or prosōpa). In classical Hellenistic and Medieval practice, a planet in its own Decan holds minor essential dignity (+1 Face). Classical Decans cycle in descending Chaldean planetary order starting with Mars at 0° Aries (♄ -> ♃ -> ♂ -> ☉ -> ♀ -> ☿ -> ☽): Aries ♂☉♀ • Taurus ☿☽♄ • Gemini ♃♂☉ • Cancer ♀☿☽ • Leo ♄♃♂ • Virgo ☉♀☿ • Libra ☽♄♃ • Scorpio ♂☉♀ • Sagittarius ☿☽♄ • Capricorn ♃♂☉ • Aquarius ♀☿☽ • Pisces ♄♃♂. Modern & Vedic (Drekkana D-3) systems instead assign the three 10° thirds by element Triplicity: 1st decan = same sign, 2nd decan = 5th sign, 3rd decan = 9th sign of the same element.",
        preparation_notes: "Toggle Decan dividers and Chaldean ruler glyphs directly on the wheel via Chart Defaults -> Wheel Geometry -> Zodiac Ring Style -> Decans (10°).",
        keywords: &[
            "Decans",
            "Decanates",
            "Faces",
            "Chaldean",
            "Drekkana",
            "D3",
            "Sign Subdivisions",
            "10 degrees",
        ],
        related_slugs: &[
            "kb://traditions/essential-dignities-receptions",
            "kb://traditions/sect-hairesis",
            "kb://traditions/nakshatras-lunar-mansions",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/mars.jpg"),
        nasa_id: Some("PIA04591"),
        nasa_credit: Some("NASA / JPL-Caltech / USGS"),
        nasa_url: Some("https://science.nasa.gov/mars/"),
        science_facts: &[
            FactPair("Partition Size", "36 × 10° Sectors = 360° Ecliptic Circle"),
            FactPair(
                "Classical Sequence",
                "Chaldean Descending Speed (♄ ♃ ♂ ☉ ♀ ☿ ☽)",
            ),
            FactPair(
                "Triplicity / D-3 Order",
                "1st: Same Sign • 2nd: +120° (5th) • 3rd: +240° (9th)",
            ),
        ],
        sources: &[
            "Firmicus Maternus — Mathesis",
            "William Lilly — Christian Astrology (1647)",
            "Brihat Parashara Hora Shastra — Drekkana (D-3)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/sabian-symbols",
        category: "traditions",
        title: "Sabian Symbols (360° Ecliptic Degree Cycle)",
        subtitle: "1925 Marc Edmund Jones & Elsie Wheeler degree taxonomy • 180° polarity axes & 5-fold structure",
        symbol: "◎",
        astronomy: "Maps continuous ecliptic longitudes [0°, 360°) across all 360 integral zodiac degrees from 1° Aries (0°00′–0°59′59″ Aries) through 30° Pisces (29°00′–29°59′59″ Pisces) using the 1-indexed ceiling convention: index = floor(lon mod 360) + 1. Opposite points pair symmetrically across 180° axes (Polarities), while each 30° sign hosts 6 five-degree sequences, two 15° scenes, and three 10° decans.",
        astrology: "Originating in San Diego in 1925 when Marc Edmund Jones and clairvoyant Elsie Wheeler recorded vivid visual vignettes for 360 shuffled degree cards, the Sabian system offers degree-resolution symbolic texture for natal planets, Ascendant, Midheaven, Arabic Parts, and slow outer transits. Later cyclic structuring (1973) grouped every five degrees into progressive Impulse, Contrast, Synthesis, Form, and Release phases. PARABOLA ships newly authored FOSS interpretations alongside pre-1929 Public Domain plates from Urania's Mirror (1824) and Cellarius's Harmonia Macrocosmica (1660).",
        preparation_notes: "Inspect any planet or angle's live Sabian degree directly in Chart View -> Planet Inspector, browse all 360 degrees in Knowledgebase -> Sabian Symbols (360°), or query via CLI (`parabola kb sabian --lon 134.5`) and `GetSabianSymbol` intents.",
        keywords: &[
            "Sabian Symbols",
            "360 Degrees",
            "Elsie Wheeler",
            "Marc Edmund Jones",
            "Polarity",
            "Degree Meanings",
        ],
        related_slugs: &[
            "kb://sabian/aries-1",
            "kb://sabian/leo-15",
            "kb://traditions/decans-faces",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain via Wikimedia Commons",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Degree Mapping Rule",
                "1-based ceiling: 0°00′–0°59′59″ -> 1°, 29°00′–29°59′59″ -> 30°",
            ),
            FactPair(
                "Ecliptic Resolution",
                "360 × 1° Degrees • 72 × 5° Sequences • 24 × 15° Scenes",
            ),
            FactPair(
                "Historical Origin",
                "San Diego, 1925 (Marc Edmund Jones & Elsie Wheeler)",
            ),
            FactPair(
                "Visual Plates License",
                "Public Domain (1660 Harmonia Macrocosmica & 1824 Urania's Mirror)",
            ),
        ],
        sources: &[
            "1925 San Diego Degree Taxonomy (Jones & Wheeler)",
            "Sidney Hall — Urania's Mirror (London, 1824, Public Domain)",
            "Andreas Cellarius — Harmonia Macrocosmica (Amsterdam, 1660, Public Domain)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/vimshottari-dasha",
        category: "traditions",
        title: "Vimshottari & Yogini Dashas (Vedic Planetary Time-Lords)",
        subtitle: "120-year lunar Nakshatra Mahadasha–Pranadasha hierarchy & 36-year Yogini cycle",
        symbol: "⏳",
        astronomy: "Anchors strictly to the Moon's (or Lagna's) true sidereal longitude across the 27 equal 13°20′ Nakshatras. The fraction remaining inside the birth Nakshatra sets the exact birth Mahadasha balance, while all 9×9×9 sub-periods partition unclipped parent durations via exact rational planetary year ratios.",
        astrology: "In Brihat Parashara Hora Shastra (BPHS), Vimshottari spans 120 years across Ketu (7y), Venus (20y), Sun (6y), Moon (10y), Mars (7y), Rahu (18y), Jupiter (16y), Saturn (19y), and Mercury (17y), drilling cleanly through Mahadasha (L1), Antardasha (L2), Pratyantardasha (L3), Sookshmadasha (L4), and Pranadasha (L5). PARABOLA also computes the 36-year Yogini Dasha cycle (Mangala 1y -> Pingala 2y -> Dhanya 3y -> Bhramari 4y -> Bhadrika 5y -> Ulka 6y -> Siddha 7y -> Sankata 8y) and supports 365.2422d solar, 365.25d Julian, 365.2564d sidereal, and 360d Savana year bases. Periods of the natural malefics (Saturn, Mars, Rahu, Ketu, and to a lesser degree the Sun) are traditionally read as more demanding, though results depend on the lord's dignity, house and aspects in the natal chart: a well-placed Saturn dasha can be among the most productive of a life.",
        preparation_notes: "Sidereal charts automatically bake Vimshottari Dasha telemetry into Chart View and exports. Subscribe to upcoming L1/L2/L3 Dasha Shift alerts from the Chart Dashas banner, Dasha Explorer, or Notification Bus. When a demanding period begins, classical practice favours steady routine, service and patience over force; every period ends on a known date.",
        keywords: &[
            "Vimshottari",
            "Dasha",
            "Yogini",
            "Mahadasha",
            "Antardasha",
            "Pratyantardasha",
            "Jyotish",
            "Nakshatra",
        ],
        related_slugs: &[
            "kb://transits/challenging-periods",
            "kb://traditions/nakshatras-lunar-mansions",
            "kb://traditions/vedic-square-charts",
            "kb://traditions/ayanamsa-sidereal-zodiac",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("GSFC_20171208_Archive_e000868"),
        nasa_credit: Some("NASA / Goddard Space Flight Center / LRO"),
        nasa_url: Some("https://science.nasa.gov/moon/"),
        science_facts: &[
            FactPair(
                "Vimshottari Cycle",
                "120 Years (Ketu 7 • ♀20 • ☉6 • ☽10 • ♂7 • ☊18 • ♃16 • ♄19 • ☿17)",
            ),
            FactPair(
                "Yogini Cycle",
                "36 Years (Mangala 1..Sankata 8; start = (Nak0 + 3) mod 8)",
            ),
            FactPair(
                "Supported Year Bases",
                "365.2422d Solar • 365.25d Julian • 365.2564d Sidereal • 360d Savana",
            ),
            FactPair(
                "Resolution Depth",
                "5 Levels: Mahadasha -> Antardasha -> Pratyantardasha -> Sookshma -> Prana",
            ),
        ],
        sources: &[
            "Brihat Parashara Hora Shastra (BPHS), Chapters 46–47",
            "Mantreswara — Phaladeepika (Dasha Balance & Antardasha)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/vedic-square-charts",
        category: "traditions",
        title: "Vedic Square Charts (North Indian Diamond & South Indian Fixed Grid)",
        subtitle: "Two classical Rashi D-1 rectangular geometries preserving house vs sign orientation",
        symbol: "❖",
        astronomy: "Projects exact ecliptic planetary longitudes and sidereal Whole-Sign Rashi boundaries onto planar geometric matrices instead of circular horizons, highlighting whole-sign angular kendras (1-4-7-10) and trinal konas (1-5-9).",
        astrology: "The North Indian (Lagna Kundali) chart keeps the 12 houses fixed counter-clockwise starting from the top-center Lagna diamond, rotating the movable 1–12 Rashi numbers inside each polygon. The South Indian (Rashi Kundali) chart keeps the 12 signs fixed clockwise around the perimeter starting with Aries in the top-row second cell (Pisces at top-left), marking the Ascendant with a double diagonal hatch and dedicating the open center 2×2 square to Ayanamsa, Janma Nakshatra, and active Vimshottari Dashas.",
        preparation_notes: "Switch freely between Circular Wheel, North Indian Diamond, and South Indian Square at the top of Chart View or set your default layout in Chart Defaults -> Jyotish / Sidereal.",
        keywords: &[
            "North Indian Chart",
            "South Indian Chart",
            "Kundali",
            "Rashi",
            "Vedic Square",
            "Kendra",
            "Jyotish",
        ],
        related_slugs: &[
            "kb://traditions/vimshottari-dasha",
            "kb://traditions/nakshatras-lunar-mansions",
            "kb://traditions/ayanamsa-sidereal-zodiac",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain via Wikimedia Commons",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "North Indian Layout",
                "Fixed 12 Houses (CCW from top diamond) • Movable Rashi 1–12",
            ),
            FactPair(
                "South Indian Layout",
                "Fixed 12 Rashis (CW from Pis/Ari top row) • Lagna Diagonal Hatch",
            ),
            FactPair(
                "Kendra Pillars",
                "Houses 1, 4, 7, 10 form the central North diamond & South sides",
            ),
        ],
        sources: &[
            "Brihat Parashara Hora Shastra — Rashi Chakra & Kendra Symmetry",
            "Varahamihira — Brihat Jataka (Zodiacal Rashi Tradition)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/shodashavarga",
        category: "traditions",
        title: "Shodashavarga (Sixteen Classical & Nadi Divisional Harmonics)",
        subtitle: "Parashari D-1 through D-60 plus higher D-81, D-108 & D-150 harmonics with convention controls",
        symbol: "⊞",
        astronomy: "Maps each 30° sidereal Rashi through exact arithmetic or conditional odd/even/movable/fixed/dual sign-step formulas into sub-divisions down to 0°12' (D-150), with birth-time ±Δt boundary sensitivity checks.",
        astrology: "Each harmonic probes a domain of life (D-2 Hora wealth, D-3 Drekkana siblings/courage, D-9 Navamsha spouse/dharma, D-10 Dashamsha career, D-60 Shashtiamsha root karma). Alternative lineages (Jagannatha, Somanatha, Kashinatha, Parivritti) remain explicitly selectable alongside Vargottama and Pushkara flags.",
        preparation_notes: "Inspect the Shodashavarga grid and toggle D-2/D-3/D-24/D-30/D-60/D-108/D-150 conventions or run ±Δt sensitivity in Observatory -> Varga Explorer.",
        keywords: &[
            "Shodashavarga",
            "Varga",
            "D9",
            "Navamsha",
            "D10",
            "D60",
            "Vargottama",
            "Pushkara",
        ],
        related_slugs: &[
            "kb://traditions/d150-nadiamsa",
            "kb://traditions/shadbala-and-avasthas",
            "kb://traditions/vedic-square-charts",
        ],
        preset_query_key: Some("observatory:varga_explorer"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "BPHS Sixteen",
                "D-1, 2, 3, 4, 7, 9, 10, 12, 16, 20, 24, 27, 30, 40, 45, 60",
            ),
            FactPair(
                "Higher Harmonics",
                "D-81 (Navanavamsha), D-108 (Ashtottaramsha), D-150 (Nadiamsha)",
            ),
            FactPair(
                "Special Dignities",
                "Vargottama (D1=D9 sign) • Pushkara Navamsha & Pushkara Bhaga",
            ),
        ],
        sources: &[
            "Brihat Parashara Hora Shastra (BPHS), Chapters 6–7 — Shodashavarga",
            "Jaimini & South Indian Hora/Drekkana Lineages",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/d150-nadiamsa",
        category: "traditions",
        title: "Nadiamsha (D-150 Equal 0°12' & Unequal Shodashavarga 150)",
        subtitle: "Rectification-grade 150-part zodiacal cell mapping from Chandra Kala Nadi & Deva Keralam",
        symbol: "⋈",
        astronomy: "Partitions each 30° sign either uniformly into 150 cells of 0°12'00\" (720\") or unevenly via the least-common-denominator union of all 16 Parashari Shodashavarga boundaries (151 rational cusps yielding 150 unequal sub-intervals).",
        astrology: "Because the tropical/sidereal Lagna advances ~1° every ~4 minutes (~0°12' every ~48 seconds at mid-latitudes), Nadiamsha transitions act as the finest classical rectification microscope. Movable signs count forward, fixed signs reverse (150 down to 1), and dual signs cycle from mid-cycle.",
        preparation_notes: "Pair D-150 cell lookup with the ±Δt Birth-Time Sensitivity table in Observatory -> Varga Explorer.",
        keywords: &[
            "D150",
            "Nadiamsa",
            "Nadiamsha",
            "Deva Keralam",
            "Chandra Kala Nadi",
            "Rectification",
        ],
        related_slugs: &[
            "kb://traditions/shodashavarga",
            "kb://traditions/vedic-square-charts",
        ],
        preset_query_key: Some("observatory:varga_d150"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Equal Cell Width",
                "0°12'00\" (720 arcseconds; 150 cells per 30° sign)",
            ),
            FactPair(
                "Unequal Partitions",
                "150 cells derived from union of Shodashavarga divisors",
            ),
            FactPair(
                "Modality Direction",
                "Movable +1..150 • Fixed 150..1 • Dual 76..150,1..75",
            ),
        ],
        sources: &[
            "Achyuta — Deva Keralam (Chandra Kala Nadi)",
            "Satyacharya — Satya Jatakam (Nadiamsa Tradition)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/shadbala-and-avasthas",
        category: "traditions",
        title: "Shadbala (Six-Fold Strength), Vimsopaka & Classical Avasthas",
        subtitle: "Exact virupa quantification across Sthana, Dig, Kala, Cheshta, Naisargika & Drik Bala",
        symbol: "⚖",
        astronomy: "Integrates ecliptic longitude, Sripati Bhava Madhyas, declination-derived Kranti (Krantivarta), synodic solar phase angles, true solar-noon/midnight illumination, retrograde Cheshta arc, and planetary velocity into virupa totals (60 virupas = 1 rupa).",
        astrology: "Six strengths combine into Ishta vs. Kashta Phala, Bhava Bala (Bhavadhipati, Bhava Dig, Bhava Drik), Vimsopaka Bala (20-point Shodashavarga weighted average), Baladi/Jagradadi/Deeptadi/Lajjitadi Avasthas, and quantitative qualification of Pancha Mahapurusha and Neecha Bhanga Yogas.",
        preparation_notes: "Open Observatory -> Planetary Strength (Shadbala) to inspect all 6 virupa pillars, minimum rupa thresholds, and 5-state Yoga statuses.",
        keywords: &[
            "Shadbala",
            "Virupa",
            "Rupa",
            "Bhava Bala",
            "Vimsopaka",
            "Avastha",
            "Ishta Phala",
            "Yoga",
        ],
        related_slugs: &[
            "kb://traditions/shodashavarga",
            "kb://traditions/essential-dignities-receptions",
        ],
        preset_query_key: Some("observatory:shadbala"),
        image_asset: Some("assets/knowledge/nasa/jupiter.jpg"),
        nasa_id: Some("PIA02873"),
        nasa_credit: Some("NASA / JPL / Cassini"),
        nasa_url: Some("https://science.nasa.gov/jupiter/"),
        science_facts: &[
            FactPair("Units", "60 Virupas (Shashtiamshas) = 1.00 Rupa"),
            FactPair(
                "Required Rupas",
                "Su 6.5 • Mo 6.0 • Ma 5.0 • Me 7.0 • Ju 6.5 • Ve 5.5 • Sa 5.0",
            ),
            FactPair(
                "Naisargika Fixed",
                "Su 60 • Mo 51.43 • Ve 42.86 • Ju 34.29 • Me 25.71 • Ma 17.14 • Sa 8.57",
            ),
        ],
        sources: &[
            "Sripati — Sripati Paddhati (Mathematical Shadbala & Bhava Bala)",
            "Brihat Parashara Hora Shastra (BPHS), Chapters 27 & 45",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/ashtakavarga",
        category: "traditions",
        title: "Ashtakavarga, Shodhana Reductions & Kakshya Transit Timing",
        subtitle: "8-contributor Bindu/Rekha matrices (SAV 337), Shodhya Pinda & 3°45' Kakshya sub-lords",
        symbol: "❖",
        astronomy: "Divides each 30° sign into eight exact 3°45' Kakshyas ruled in order of slowest to fastest orbital speed (Saturn, Jupiter, Mars, Sun, Venus, Mercury, Moon, Lagna) and scores benefic houses relative to all seven classical planets plus Lagna.",
        astrology: "Sarvashtakavarga (SAV) sums to 337 bindus across the 12 signs (28–30+ indicates strong natal support). Trikona and Ekadhipatya Shodhana strip redundant points before Shodhya Pinda multiplication; transits turn maximally fruitful when passing both high-BAV signs and an active benefic 3°45' Kakshya.",
        preparation_notes: "Inspect the 7-planet BAV matrix, 337 SAV wheel, and Kakshya transit evaluator in Observatory -> Ashtakavarga.",
        keywords: &[
            "Ashtakavarga",
            "BAV",
            "SAV",
            "337",
            "Bindu",
            "Kakshya",
            "Trikona Shodhana",
            "Ekadhipatya",
            "Shodhya Pinda",
        ],
        related_slugs: &[
            "kb://traditions/shadbala-and-avasthas",
            "kb://traditions/dasha-systems",
        ],
        preset_query_key: Some("observatory:ashtakavarga"),
        image_asset: Some("assets/knowledge/nasa/saturn.jpg"),
        nasa_id: Some("PIA06193"),
        nasa_credit: Some("NASA / JPL / Space Science Institute"),
        nasa_url: Some("https://science.nasa.gov/saturn/"),
        science_facts: &[
            FactPair(
                "Total SAV",
                "337 Bindus (Su 48 + Mo 49 + Ma 39 + Me 54 + Ju 56 + Ve 52 + Sa 39)",
            ),
            FactPair(
                "Kakshya Width",
                "3°45'00\" (8 Kakshyas × 12 signs = 96 zodiacal slices)",
            ),
            FactPair(
                "Reductions",
                "Trikona Shodhana (trines) followed by Ekadhipatya (dual signs)",
            ),
        ],
        sources: &[
            "Brihat Parashara Hora Shastra (BPHS), Chapters 66–72",
            "Varahamihira — Brihat Jataka, Chapter 9 (Ashtakavarga)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/dasha-systems",
        category: "traditions",
        title: "Classical Jyotish Dasha Suite (Vimshottari to Kalachakra)",
        subtitle: "Rational nanosecond u128 hierarchies for Vimshottari, Ashtottari, Yogini, Dwisaptati, Shattrimshat & Kalachakra",
        symbol: "⏳",
        astronomy: "Measures exact elapsed arc inside the Janma Nakshatra (or Pada for Kalachakra) as an integer rational tick ratio to guarantee zero floating-point boundary drift down through L4 Sookshmadasha and L5 Pranadasha.",
        astrology: "Conditional Udu Dashas apply alongside universal 120-year Vimshottari: 108y Ashtottari (28-nakshatra with Abhijit or Ardra), 36y Yogini, 72y Dwisaptati Sama (Lagna/7th lord mutual placement), 36y Shattrimshat Sama (day Sun / night Moon Lagna), and Apasavya/Savya Kalachakra with Deha & Jeeva Rashis.",
        preparation_notes: "Switch systems and year basis (365.2422d, 365.25d, 365.2564d, Savana 360d) on the Dasha Timeline or Temporal Query Lab.",
        keywords: &[
            "Dasha",
            "Vimshottari",
            "Ashtottari",
            "Yogini",
            "Dwisaptati",
            "Shattrimshat",
            "Kalachakra",
            "Pranadasha",
        ],
        related_slugs: &[
            "kb://traditions/vimshottari-dasha",
            "kb://traditions/jaimini-sutras",
        ],
        preset_query_key: Some("observatory:dasha_explorer"),
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("PIA00405"),
        nasa_credit: Some("NASA / JPL"),
        nasa_url: Some("https://science.nasa.gov/moon/"),
        science_facts: &[
            FactPair(
                "Temporal Precision",
                "Exact u128 nanosecond rational partitioning through Level 5",
            ),
            FactPair(
                "Conditional Rules",
                "Dwisaptati (L1/L7 exchange) • Shattrimshat (Day Sun / Night Moon)",
            ),
            FactPair(
                "Kalachakra Keys",
                "Deha Rashi (physical) & Jeeva Rashi (vital) by Savya/Apasavya Pada",
            ),
        ],
        sources: &[
            "Brihat Parashara Hora Shastra (BPHS), Chapters 46–48",
            "Kalyana Varma — Saravali (Kalachakra & Conditional Dashas)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/jaimini-sutras",
        category: "traditions",
        title: "Jaimini Sutras (Chara Karakas, Arudha Padas, Argala & Chara Dasha)",
        subtitle: "Sign-based Parashara-independent Rashi Drishti, Karakamsa/Svamsa, AL/UL & KN Rao / PVR Dashas",
        symbol: "◈",
        astronomy: "Ranks planets strictly by degrees traveled inside any 30° sign (measuring Rahu/Ketu backward from 30° = 30° − deg) while modeling symmetric Rashi Drishti across Movable, Fixed, and Dual signs rather than planetary opposition longitudes.",
        astrology: "Covers 7- and 8-Chara-Karaka conventions (AK down to DK), Swami Bala dual-lord selection (Saturn/Rahu in Aquarius, Mars/Ketu in Scorpio), Karakamsa vs. Svamsa, Arudha Padas with 1st/7th exception shift (+9 signs), Argala/Virodhargala obstructions, and sign-based Chara, Narayana, Sthira & Shoola Dashas.",
        preparation_notes: "Inspect the Jaimini Observatory tab to toggle 7-Karaka Fixed vs. 8-Karaka Varaha/Sub-degrees and compare Chara vs. Narayana Dasha.",
        keywords: &[
            "Jaimini",
            "Atmakaraka",
            "Karakamsa",
            "Svamsa",
            "Arudha",
            "Upapada",
            "Argala",
            "Rashi Drishti",
            "Chara Dasha",
            "Narayana Dasha",
        ],
        related_slugs: &[
            "kb://traditions/dasha-systems",
            "kb://traditions/shodashavarga",
            "kb://traditions/karaka-atmakaraka",
            "kb://traditions/karaka-amatyakaraka",
            "kb://traditions/karaka-bhratrikaraka",
            "kb://traditions/karaka-matrikaraka",
            "kb://traditions/karaka-pitrikaraka",
            "kb://traditions/karaka-putrakaraka",
            "kb://traditions/karaka-gnatikaraka",
            "kb://traditions/karaka-darakaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rahu/Ketu Degree",
                "Measured retrogressively inside sign: 30° − (lon mod 30°)",
            ),
            FactPair(
                "Arudha Exception",
                "If Arudha falls in H1 or H7 from seed sign, shift +9 signs (H10)",
            ),
            FactPair(
                "Rashi Drishti",
                "Movable->Fixed (adj skip); Fixed->Movable (adj skip); Dual<->Dual",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras",
            "K.N. Rao & P.V.R. Narasimha Rao — Jaimini Chara & Narayana Dasha Frameworks",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-atmakaraka",
        category: "traditions",
        title: "Atmakaraka (AK) — The Soul Significator",
        subtitle: "Highest degree in its sign • King of the chart • Karakamsa as the soul's own navamsa chart",
        symbol: "◈",
        astronomy: "Selection is purely by rank of the degrees already travelled inside the sign: the planet with the largest degree-and-minute count becomes Atmakaraka, and the Chara Karaka ladder continues downward from that maximum. In the 8-Karaka scheme Rahu joins the ranking and is counted retrogressively as 30° − (longitude mod 30°), so Rahu at 5° of a sign ranks as 25°; in the 7-Karaka scheme only Sun through Saturn are ranked. Ties are first separated by minutes and seconds of arc, and where an exact tie survives schools differ — some prefer the earlier natural order of the planets, others the stronger Shadbala.",
        astrology: "The Atmakaraka is the king and the other karakas its ministers: it shows the soul itself and the lesson it has come to work through. The AK's planet colours that lesson — Saturn as AK brings discipline, service and slow endurance, the Moon emotional attachment and public care, Mars the training of will and conflict — and its sign, house and navamsa show where the soul's attention is poured. Karakamsa, the navamsa sign held by the AK, is read as a chart of the soul in its own right: the 12th from it is examined for moksha and renunciation, the 5th for mantra and poorva punya, the 4th for inner happiness and home. A clean AK supports steady self-knowledge; a heavily afflicted one is read as ego friction with the soul's purpose, and the AK's dispositor and Karakamsa are used to judge the remedy. In Jaimini practice the AK also anchors the reading of every other karaka, since each is interpreted from its relation to the AK.",
        preparation_notes: "Open the Jaimini Sutras panel to read the eight Chara Karakas in rank order, then compare the top row with the optional karaka badges drawn on the chart wheel; both read the same degree table, so the badge labelled AK must always be the same planet as the first row. Switch between the 7- and 8-Karaka schemes there to see how adding Rahu can change the title holder.",
        keywords: &[
            "Atmakaraka",
            "Chara Karaka",
            "Karakamsa",
            "Navamsa",
            "Soul",
            "Jaimini",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-amatyakaraka",
            "kb://traditions/karaka-darakaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Highest degrees inside the sign = Atmakaraka (AK)",
            ),
            FactPair(
                "Karakamsa",
                "Navamsa sign of the AK, read as the soul's own chart",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-amatyakaraka",
        category: "traditions",
        title: "Amatyakaraka (AmK) — The Minister Significator",
        subtitle: "Second-highest degree in its sign • Career, counsel & means of livelihood",
        symbol: "◈",
        astronomy: "The planet holding the next lower degree count after the Atmakaraka becomes Amatyakaraka, and the ladder continues down to the minimum. Because the title is relative rather than absolute, including Rahu (counted backwards as 30° − (longitude mod 30°)) in the 8-Karaka scheme can insert a new rung and shift every rank below the AK. Near-equal degrees are separated by minutes and seconds, with residual ties left to the school's preference of natural order or Shadbala.",
        astrology: "The Amatyakaraka is the king's minister: it shows the counsel the soul keeps, the profession that sustains the life, and the practical means of livelihood. Its planet and sign describe the style of work — Mercury as AmK for commerce and communication, Saturn for labour and administration, Venus for art and negotiation — while its house, navamsa and the 10th house from Karakamsa show where that work bears fruit. A strong AmK supports the AK's purposes and is read as a capable advisor; an afflicted AmK is discussed as misdirected counsel, poor advice or unstable income. AK and AmK together in one sign, or in mutual aspect or exchange, is a combination Jaimini authors treat as a source of position and royal support in the chart.",
        preparation_notes: "Open the Jaimini Sutras panel and read the karaka ladder down from Atmakaraka; the second row is AmK. The optional karaka badges on the chart wheel mark the same planet, so the AmK badge and the second panel row should agree, and the house it occupies can be compared with the career reading elsewhere in the app.",
        keywords: &[
            "Amatyakaraka",
            "Chara Karaka",
            "Career",
            "Livelihood",
            "Minister",
            "Jaimini",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-atmakaraka",
            "kb://traditions/karaka-bhratrikaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Second-highest degrees inside the sign = Amatyakaraka (AmK)",
            ),
            FactPair(
                "Relative Rank",
                "Adding Rahu in the 8-Karaka scheme can shift every rung below the AK",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-bhratrikaraka",
        category: "traditions",
        title: "Bhratrikaraka (BK) — The Sibling Significator",
        subtitle: "Third-highest degree in its sign • Siblings, courage & the guru in some schools",
        symbol: "◈",
        astronomy: "Third from the top of the degree ranking: the planet with the third-largest count of degrees inside its sign. Rahu is ranked only in the 8-Karaka scheme, where it is measured as 30° − (longitude mod 30°); omitting it in the 7-Karaka scheme promotes the fourth planet into this rung. Ties between neighbouring degrees are settled first by minutes and seconds, then — where exact — by the school's natural-order or Shadbala convention.",
        astrology: "The Bhratrikaraka governs brethren and the courage with which one meets life (sahasa), and it is read from the third house and the third from the Karakamsa. Its planet and sign show the flavour of sibling relations — a benefic and well-placed BK is read as supportive brothers and sisters, an afflicted one as distance, rivalry or a sibling who needs help. Because the rung also carries valour and initiative, a strong BK is discussed as the significator of enterprise and of standing up for oneself. In several schools the third karaka is additionally taken as the karaka of the guru and of preceptors, so the same planet is examined for teachers and initiation. Its condition relative to the AK indicates whether that courage serves the soul's purpose or fights it.",
        preparation_notes: "Read the third row of the Chara Karaka ladder in the Jaimini Sutras panel, then check the optional karaka badges on the chart wheel for the same planet labelled BK. Note that toggling the 8-Karaka scheme in that panel can move this rung to another planet entirely, which is worth seeing before concluding anything about siblings or teachers.",
        keywords: &[
            "Bhratrikaraka",
            "Chara Karaka",
            "Siblings",
            "Courage",
            "Guru",
            "Jaimini",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-amatyakaraka",
            "kb://traditions/karaka-matrikaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Third-highest degrees inside the sign = Bhratrikaraka (BK)",
            ),
            FactPair(
                "Dual Role",
                "Brethren and courage; also the guru karaka in several schools",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-matrikaraka",
        category: "traditions",
        title: "Matrikaraka (MK) — The Mother Significator",
        subtitle: "Fourth-highest degree in its sign • Mother, home, education & happiness",
        symbol: "◈",
        astronomy: "Occupies the fourth rung of the degree ranking, holding the fourth-largest count of degrees inside its sign. Rahu, ranked only in the 8-Karaka scheme and counted retrogressively as 30° − (longitude mod 30°), can occupy this rung and push the classical planets down. Ambiguous degrees are resolved by minutes and seconds first, and by the school's natural-order or Shadbala rule if the tie is exact.",
        astrology: "The Matrikaraka signifies the mother, the home one grows up in, early education and the capacity for happiness — it is read from the fourth house and the fourth from the Karakamsa. Its planet and sign describe the mother's temperament and the tone of the household: Venus as MK for comfort and affection, Saturn for duty and deprivation, the Moon for a nurturing but emotionally variable home. A benefic, unafflicted MK is read as a settled childhood and a supportive mother; an afflicted one as disruption at home, interrupted schooling or a mother whose care carried a cost. Because the rung also carries happiness and inner contentment, its strength is examined whenever emotional foundations are in question, and its relation to the AK shows whether that foundation supports the soul's work.",
        preparation_notes: "Read the fourth row of the Chara Karaka ladder in the Jaimini Sutras panel and confirm it against the optional karaka badges on the chart wheel, where the same planet carries the MK label. Comparing that planet's house with the fourth-house reading elsewhere in the app gives a quick cross-check of the matrikaraka testimony.",
        keywords: &[
            "Matrikaraka",
            "Chara Karaka",
            "Mother",
            "Home",
            "Education",
            "Happiness",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-bhratrikaraka",
            "kb://traditions/karaka-pitrikaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Fourth-highest degrees inside the sign = Matrikaraka (MK)",
            ),
            FactPair(
                "Domain",
                "Mother, home, early education and happiness (4th house)",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-pitrikaraka",
        category: "traditions",
        title: "Pitrikaraka (PiK) — The Father Significator",
        subtitle: "Appears only in the 8-Karaka scheme with Rahu • Father, paternal line & inheritance",
        symbol: "◈",
        astronomy: "The Pitrikaraka exists only in the 8-Karaka scheme, which ranks Rahu together with the seven classical planets; it holds one of the middle rungs of that ladder and disappears entirely when Rahu is dropped. Rahu enters the ranking retrogressively as 30° − (longitude mod 30°), so its apparent low degree can place it high in the ladder, and near-equal degrees are otherwise resolved by minutes and seconds and then by the school's tie convention. Because the rung depends on Rahu being counted at all, the 7- and 8-Karaka schemes can give different father significators for the same chart.",
        astrology: "In the 8-Karaka scheme the Pitrikaraka signifies the father, the paternal line and what is inherited from it — authority, family duty and the model of the father one carries. Its planet and sign describe the father's character and the shape of his influence: a strong, well-supported PiK is read as a present and capable father, an afflicted one as absence, severity or a father whose burden the native takes up. Where the rung is unavailable, as in the 7-Karaka scheme, the father is judged instead from the Sun and the ninth house and the 9th from the Karakamsa, so the same testimony is recovered by a different route. The PiK's relation to the AK is examined for whether paternal inheritance helps or obstructs the soul's own direction.",
        preparation_notes: "Switch the Jaimini Sutras panel to the 8-Karaka scheme to see whether a Pitrikaraka appears at all, and read its rung there; the optional karaka badges on the chart wheel only show PiK when that scheme is active. In the 7-Karaka scheme use the Sun and ninth-house testimony instead and treat the missing badge as information rather than a fault.",
        keywords: &[
            "Pitrikaraka",
            "Chara Karaka",
            "Father",
            "Rahu",
            "8-Karaka Scheme",
            "Jaimini",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-matrikaraka",
            "kb://traditions/karaka-putrakaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Scheme Dependence",
                "Exists only when Rahu is ranked (8-Karaka scheme)",
            ),
            FactPair(
                "Fallback",
                "Without PiK the father is read from the Sun and the 9th house",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-putrakaraka",
        category: "traditions",
        title: "Putrakaraka (PK) — The Children & Creativity Significator",
        subtitle: "Middle rung of the ladder • Children, students, creative output & intelligence",
        symbol: "◈",
        astronomy: "Selected purely by degree rank inside the sign, the Putrakaraka sits among the middle rungs of the ladder — the fifth when the Pitrikaraka is omitted in the 7-Karaka scheme. Rahu is ranked only in the 8-Karaka scheme, counted as 30° − (longitude mod 30°), and its presence reshuffles the rungs above and below. Ties are first split by minutes and seconds of arc and then, if exact, by the school's natural-order or Shadbala preference.",
        astrology: "The Putrakaraka signifies children, pupils, creative output and the intelligence that produces them, and is read from the fifth house and the fifth from the Karakamsa. Its planet and sign describe the kind of creativity at work — Jupiter as PK for teaching and generous expansion, Mercury for cleverness and quick learning, Venus for artistic form — and its affliction is traditionally examined when children, students or fertility are in difficulty. The 5th from the Karakamsa is also read for mantra, poorva punya and the merit carried into this life, so the same rung is used for spiritual as well as biological progeny. A PK that is strong and well related to the AK is read as talent that serves the soul's purpose; a troubled one as creative energy that finds no sanctioned outlet.",
        preparation_notes: "Find the Putrakaraka rung in the Jaimini Sutras panel and confirm it with the optional PK badge on the chart wheel; both come from the same degree table, so they cannot disagree unless the karaka scheme was toggled between the two views. Try both the 7- and 8-Karaka schemes there to see which planet holds the rung in each.",
        keywords: &[
            "Putrakaraka",
            "Chara Karaka",
            "Children",
            "Creativity",
            "Intelligence",
            "Jaimini",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-pitrikaraka",
            "kb://traditions/karaka-gnatikaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Middle rung of the degree ladder (fifth in the 7-Karaka scheme)",
            ),
            FactPair(
                "Domain",
                "Children, students, creative output and mantra (5th house)",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-gnatikaraka",
        category: "traditions",
        title: "Gnatikaraka (GK) — The Relative & Rival Significator",
        subtitle: "Second-lowest degree in its sign • Kin, rivals, disease, obstacles & litigation",
        symbol: "◈",
        astronomy: "The Gnatikaraka is the second-lowest rung of the degree ranking and gives way to the Darakaraka only at the minimum. Rahu takes part only in the 8-Karaka scheme, counted retrogressively as 30° − (longitude mod 30°), and its inclusion can displace the planet that would otherwise hold this rung; ties at the bottom of the ladder are resolved by minutes and seconds and then by the school's tie rule.",
        astrology: "Gnati means kinsmen, and the Gnatikaraka covers relatives and cousins as well as rivals, obstacles, disease and litigation — the sixth house and the sixth from the Karakamsa are read with it. Its planet and sign describe the kind of opposition life supplies: Mars as GK for open conflict and injury, Saturn for chronic obstruction and long disputes, Rahu for enemies that appear through deception or foreign ground. Because the same rung carries illness, an afflicted GK is examined in health questions and in the timing of disputes, debts and court matters. A GK that is strong but well disposed towards the AK is read as rivals who end up serving one's purpose, while one that is both strong and hostile marks contests that must be met rather than avoided.",
        preparation_notes: "Read the Gnatikaraka rung in the Jaimini Sutras panel together with the optional GK badge on the chart wheel, and check which house each places it in before forming a view on rivals, debts or illness. The scheme toggle in that panel matters here, since Rahu as GK produces quite different testimony from a classical planet.",
        keywords: &[
            "Gnatikaraka",
            "Chara Karaka",
            "Rivals",
            "Disease",
            "Litigation",
            "Obstacles",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-putrakaraka",
            "kb://traditions/karaka-darakaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Second-lowest degrees inside the sign = Gnatikaraka (GK)",
            ),
            FactPair(
                "Domain",
                "Kin, rivals, disease, obstacles and litigation (6th house)",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/karaka-darakaraka",
        category: "traditions",
        title: "Darakaraka (DK) — The Spouse Significator",
        subtitle: "Lowest degree in its sign • Spouse, partners & business associates",
        symbol: "◈",
        astronomy: "The Darakaraka is the last rung of the ladder: the planet with the smallest count of degrees inside its sign. In the 8-Karaka scheme Rahu competes for the rung too, measured retrogressively as 30° − (longitude mod 30°), and because a retrograde measure flips the ordering, a Rahu near the start of a sign can end up at the very bottom. Exact ties between the two lowest planets are settled by minutes and seconds and then by the school's natural-order or Shadbala convention.",
        astrology: "The Darakaraka signifies the spouse and, in modern Jaimini practice, business partners and the people one formally joins fortunes with; it is read from the seventh house and the seventh from the Karakamsa. The nature of the DK planet and its sign is taken to describe the partner — Venus as DK for charm and a partner of artistic or luxurious temperament, Saturn for age, seriousness or duty, Mars for energy and friction, Rahu where the 8-Karaka scheme is used for a partner outside the familiar mould. An afflicted DK is read as difficulty in marriage or partnership, and the DK's relation to the AK shows whether the union supports or consumes the soul's direction. Some authors also compare the DK with the Upapada (UL) to check the public face of marriage against the private reality.",
        preparation_notes: "Confirm the last row of the Chara Karaka ladder in the Jaimini Sutras panel against the optional DK badge on the chart wheel; the lowest-degree planet must be the same in both places. Compare that planet and its sign with the seventh-house reading elsewhere in the app, and try the 7- and 8-Karaka schemes there to see how Rahu changes the spouse testimony.",
        keywords: &[
            "Darakaraka",
            "Chara Karaka",
            "Spouse",
            "Marriage",
            "Partnership",
            "Jaimini",
        ],
        related_slugs: &[
            "kb://traditions/jaimini-sutras",
            "kb://traditions/karaka-gnatikaraka",
            "kb://traditions/karaka-atmakaraka",
        ],
        preset_query_key: Some("observatory:jaimini"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Rank Rule",
                "Lowest degrees inside the sign = Darakaraka (DK)",
            ),
            FactPair(
                "Spouse Nature",
                "DK planet and sign describe the partner's temperament",
            ),
        ],
        sources: &[
            "Maharishi Jaimini — Upadesha Sutras 1.1.10–1.1.20",
            "Sanjay Rath — Jaimini Maharishi's Upadesa Sutras",
            "K.N. Rao — Predicting Through Jaimini's Chara Dasha",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/panchanga-muhurta",
        category: "traditions",
        title: "Panchanga (Five Daily Limbs) & Electional Muhurta",
        subtitle: "Lunar-solar Tithi phases, Vara sunrise day, Nakshatra, Nitya Yoga, Karana, Choghadiya & Muhurta search",
        symbol: "☀",
        astronomy: "Computes exact Moon−Sun elongation modulo 360° for the 30 Tithis (12° each) and 60 Karanas (6° each), Sun+Moon longitude sum mod 360° for the 27 Nitya Yogas (13°20' each), and topocentric observer sunrise/sunset bounds for daytime/nighttime octant windows.",
        astrology: "Evaluates Vedic day-from-sunrise Vara, Rahu/Yamaganda/Gulika Kalam, Abhijit Muhurta (noon 8th of 15 diurnal Muhurtas), Panchaka dosha, Day/Night Choghadiya, Planetary Hora, and activity-filtered Muhurta search (Travel, Marriage, House Entry, Business, Learning, Medical).",
        preparation_notes: "Review daily limbs or sweep multi-day Muhurta election windows in Observatory -> Panchanga & Muhurta.",
        keywords: &[
            "Panchanga",
            "Tithi",
            "Vara",
            "Karana",
            "Vishti",
            "Bhadra",
            "Rahu Kalam",
            "Choghadiya",
            "Hora",
            "Muhurta",
        ],
        related_slugs: &[
            "kb://traditions/nakshatras-lunar-mansions",
            "kb://astronomy/syzygy",
        ],
        preset_query_key: Some("observatory:panchanga"),
        image_asset: Some("assets/knowledge/nasa/sun.jpg"),
        nasa_id: Some("PIA17669"),
        nasa_credit: Some("NASA / SDO / AIA"),
        nasa_url: Some("https://science.nasa.gov/sun/"),
        science_facts: &[
            FactPair(
                "Five Limbs",
                "Tithi (12° M−S) • Vara (Sunrise Day) • Nakshatra • Yoga (M+S) • Karana (6°)",
            ),
            FactPair(
                "Vishti / Bhadra",
                "7th movable Karana — flagged carefully during electional searches",
            ),
            FactPair(
                "Abhijit Muhurta",
                "Mid-day 48-min sweet spot (mean ≈ 24m around local solar noon)",
            ),
        ],
        sources: &[
            "Madhava — Kala Madhava (Vedic Calendrical Sunrise Convention)",
            "Chintamani — Muhurta Chintamani (Classical Electional Rules)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/varshaphala-tajika",
        category: "traditions",
        title: "Tajika Varshaphala (Solar Return, Panchavargiya, Sahams & Mudda)",
        subtitle: "Annual sidereal solar revolution, Muntha progression, Varshesha lord, 16 Tajika Yogas & 36 Sahams",
        symbol: "✺",
        astronomy: "Solves the exact millisecond instant each year when the sidereal Sun returns to its radical natal longitude to sub-arcsecond tolerance using Brent root-finding, and constructs annual muntha/saham coordinates.",
        astrology: "Evaluates Muntha ((Lagna + completed year − 1) mod 12), Panchavargiya Bala (20-point strength), Varshesha (Lord of the Year), the 16 Tajika Yogas (Ithasala applying within deepta orbs, Easarapha separating, Nakta, Yamaya, Manau, Kamboola), 36 diurnal/nocturnal polarity-aware Sahams, plus Mudda and Patyayini Dashas.",
        preparation_notes: "Explore annual Tajika revolutions, Varshesha candidates, and 36 Saham coordinates in Observatory -> Varshaphala & KP.",
        keywords: &[
            "Tajika",
            "Varshaphala",
            "Solar Return",
            "Muntha",
            "Varshesha",
            "Ithasala",
            "Saham",
            "Mudda Dasha",
            "Patyayini",
        ],
        related_slugs: &[
            "kb://traditions/dasha-systems",
            "kb://traditions/krishnamurti-paddhati",
        ],
        preset_query_key: Some("observatory:varshaphala_kp"),
        image_asset: Some("assets/knowledge/nasa/sun.jpg"),
        nasa_id: Some("PIA17669"),
        nasa_credit: Some("NASA / SDO"),
        nasa_url: Some("https://science.nasa.gov/sun/"),
        science_facts: &[
            FactPair(
                "Annual Year",
                "True Sidereal Solar Revolution when Δλ(Sun) = 0°",
            ),
            FactPair(
                "Mudda Dasha",
                "120-year Vimshottari proportional proportions scaled to 360° solar year",
            ),
            FactPair(
                "36 Sahams",
                "Annual Arabic-derived lots with automatic day/night polarity switching",
            ),
        ],
        sources: &[
            "Nilakantha — Tajika Nilakanthi (Samjna, Varsha & Bhava Tantra)",
            "Kesava & Balabhadra — Hayana Ratna",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/krishnamurti-paddhati",
        category: "traditions",
        title: "Krishnamurti Paddhati (KP) 4-Fold Sub-Lords & 249 Horary Prashna",
        subtitle: "Rashi-Nakshatra-Sub-SubSub uneven Vimshottari subdivisions, Placidus cuspal sub-lords & ABCDE significators",
        symbol: "◈",
        astronomy: "Subdivides each 13°20' Nakshatra unevenly in strict 120-year Vimshottari proportional ratios (Ke 7/120, Ve 20/120, Su 6/120, Mo 10/120, Ma 7/120, Ra 18/120, Ju 16/120, Sa 19/120, Me 17/120) recursively to yield 249 distinct Sign-Star-Sub boundaries and 2,193 Sub-Sub arcs.",
        astrology: "Assigns every planet and Placidus house cusp a Star Lord (result nature), Sub-Lord (final arbiter yes/no gatekeeper), and Sub-Sub Lord, ranking A-B-C-D house significators, Ruling Planets (Day, Moon Star/Sign, Lagna Star/Sign), and seeded 1–249 KP Prashna horary charts.",
        preparation_notes: "Enter any KP Horary number 1–249 or inspect natal Placidus cuspal Sub-Lords in Observatory -> Varshaphala & KP.",
        keywords: &[
            "KP",
            "Krishnamurti",
            "Sub Lord",
            "249",
            "Horary",
            "Prashna",
            "Significators",
            "Ruling Planets",
        ],
        related_slugs: &[
            "kb://traditions/varshaphala-tajika",
            "kb://traditions/ayanamsa-sidereal-zodiac",
        ],
        preset_query_key: Some("observatory:varshaphala_kp"),
        image_asset: Some("assets/knowledge/nasa/moon.jpg"),
        nasa_id: Some("PIA00405"),
        nasa_credit: Some("NASA / JPL"),
        nasa_url: Some("https://science.nasa.gov/moon/"),
        science_facts: &[
            FactPair(
                "249 Table",
                "243 Nakshatra subs + 6 sign-boundary splits across 360°",
            ),
            FactPair(
                "Boundary Verification",
                "15°00' Ari -> Ma-Ve-Ve-Sa (#10); 29°55' Ari -> Ma-Su-Ra-Sa (#22)",
            ),
            FactPair(
                "Ayanamsa Default",
                "KP New (VP-291 • swe_set_sid_mode = 5 / 45)",
            ),
        ],
        sources: &["Prof. K.S. Krishnamurti — Readers I–VI (Krishnamurti Paddhati)"],
    },
    ArticleDef {
        slug: "kb://traditions/hellenistic-and-medieval-methods",
        category: "traditions",
        title: "Tropical Dignities, Triplicities, Bounds & Primary Directions",
        subtitle: "Egyptian/Lilly bounds, Dorothean triplicity lords, Hayz/Doryphory, Dispositor trees & Spherical Directions",
        symbol: "♃",
        astronomy: "Computes spherical right ascension, ascensional difference sin(AD) = tan(δ)·tan(φ), and oblique ascension OA = RA − AD with explicit polar-circle latitude clamping (|lat| >= 90° − ε) before projecting equatorial arcs into years via Naibod (0°59'08.3\"/yr), Ptolemy (1°/yr), or Solar speed keys.",
        astrology: "Integrates 5 classical Essential Dignities (Domicile +5, Exaltation +4, Triplicity +3, Egyptian/Ptolemaic/Lilly Bound +2, Decan +1) with Peregrine scoring (−5), Mutual Receptions by sign or degree, Sect & Hayz, Cazimi/Combustion, Maltreatment/Bonification, Distributions through the Bounds, and equatorial Primary Directions.",
        preparation_notes: "Toggle Bound tables (Egyptian / Valens / Lilly) and inspect Dispositor graphs or Primary Directions in Observatory -> Tropical Research.",
        keywords: &[
            "Dignities",
            "Bounds",
            "Terms",
            "Triplicity",
            "Dorotheus",
            "Hayz",
            "Peregrine",
            "Distributions",
            "Primary Directions",
            "Naibod",
        ],
        related_slugs: &[
            "kb://traditions/essential-dignities-receptions",
            "kb://traditions/master-of-the-nativity",
            "kb://traditions/antiscia-contra-antiscia",
            "kb://traditions/how-we-use-natal-astrology",
        ],
        preset_query_key: Some("observatory:tropical_dignities"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Bound Sum",
                "Each of 12 signs has 5 bounds totaling exactly 30°",
            ),
            FactPair(
                "Egyptian Checksum",
                "Sum of lord degrees: Ju 57 • Ve 79 • Me 66 • Ma 82 • Sa 76 (=360°)",
            ),
            FactPair(
                "Polar Guard",
                "Safe fallback for circumpolar latitudes where |tan(δ)·tan(φ)| >= 1",
            ),
        ],
        sources: &[
            "Vettius Valens — Anthologies • Dorotheus of Sidon — Carmen Astrologicum",
            "Claudius Ptolemy — Tetrabiblos • Regiomontanus & Placidus — Primary Directions",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/master-of-the-nativity",
        category: "traditions",
        title: "Master of the Nativity (Oikodespotes, Kurios, Dominus Geniturae & Almuten Figuris)",
        subtitle: "Classical sovereign steward of a natal chart (subtle crown ♛ under Traditional lenses; the Sun is never Master)",
        symbol: "♛",
        astronomy: "Evaluates sect (solar horizon altitude), whole-sign angularity and witnessing (beholding vs. 2nd/6th/8th/12th aversion), solar proximity (cazimi <= 17', combust < 8.5°, under beams < 15°), true astronomical Midheaven, local sunrise-anchored unequal planetary hours, and the prenatal syzygy—taking the luminary above the horizon at a prenatal Full Moon.",
        astrology: "Traditional astrology distinguishes four offices that modern summaries often conflate: the Predominator (Epikratetor), the Master of the Nativity (Oikodespotes / Dominus Geniturae), the Lord of the Nativity (Kurios), and the Medieval Almuten Figuris.\n\n• Why the Sun Can Never Be Master of the Nativity: In classical doctrine, the Sun is the Sovereign Light and primary diurnal Predominator (the vital anchor itself), never the subordinate estate steward (Oikodespotes). Julius Firmicus Maternus (Mathesis IV.19) states explicitly that neither the Sun nor the Moon can be Lord of the Geniture because, as cosmic rulers of the whole world, they decline rulership of individual nativities. Moreover, only the five wandering planets (Saturn, Jupiter, Mars, Venus, Mercury) own zodiacal Bounds (Terms)—the Sun and Moon hold zero bounds—and the Sun cannot behold itself as an external witness or undergo heliacal phases free from its own beams.\n\n• Hellenistic Lens (Porphyry ch. 30 / Antiochus, Valens, Firmicus): First determines the Predominator by sect, horizon, and operative houses (1st, 10th, 7th, 11th, 9th; below-horizon 4th/5th secondarily; disqualifying averse/dark 12th, 8th, 6th, 2nd, 3rd—falling back to the contrary light and then the Ascendant). From the Predominator's degree, the Oikodespotes is tested in strict order: Domicile Lord -> Co-Master Bound Lord -> Exaltation -> sect-ordered Triplicity -> Face, rejecting the Sun, planets in whole-sign aversion to the Predominator, and combust (non-cazimi) planets, with Valens's 5-planet Bound Lord as universal guarantee. PARABOLA also computes Firmicus Maternus's 5-planet Dominus (ruler of the next non-luminary sign the Moon enters) and Porphyry's Kurios (Captain) using the true astronomical Midheaven and planetary visibility.\n\n• Medieval Lens (Ibn Ezra, Schoener & Bonatti): Scores all 7 classical bodies transparently across the 5 hylegical places (Sun, Moon, Ascendant, sect-reversing Lot of Fortune, and prenatal Syzygy using the above-horizon luminary at Full Moon), sunrise-anchored Day (+7) & unequal Hour (+6) rulers, and house strength (up to +12) with the verified 101-point essential checksum. If the Sun leads the raw arithmetic tally, PARABOLA displays that raw score transparently while awarding the Master of the Nativity crown (♛) to the highest-scoring eligible planet.\n\n• Subtle Crown Indicator (♛): Shown exclusively on personal natal charts when a Hellenistic or Medieval Tradition Lens is active; omitted on Live Sky, Event, Transit, or non-traditional charts, and never placed on the Sun.",
        preparation_notes: "Enable the Hellenistic or Medieval Tradition Lens to display the subtle golden crown (♛) on a person chart, or compare Oikodespotes, Firmicus Dominus, Kurios, and Almuten Figuris side by side in Observatory -> Master of the Nativity.",
        keywords: &[
            "Almuten",
            "Almuten Figuris",
            "Dominus Geniturae",
            "Crown",
            "Ibn Ezra",
            "Oikodespotes",
            "Kurios",
            "Predominator",
            "Firmicus",
            "Porphyry",
            "Master of the Nativity",
            "Syzygy",
        ],
        related_slugs: &[
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://traditions/sect-hairesis",
        ],
        preset_query_key: Some("observatory:master_of_nativity"),
        image_asset: Some("assets/knowledge/nasa/jupiter.jpg"),
        nasa_id: Some("PIA02873"),
        nasa_credit: Some("NASA / JPL / Cassini"),
        nasa_url: Some("https://science.nasa.gov/jupiter/"),
        science_facts: &[
            FactPair(
                "Non-Solar Rule",
                "Sun is a Light/Predominator, never Oikodespotes, Kurios, or Master crown",
            ),
            FactPair(
                "Five-Planet Bounds",
                "Only Saturn, Jupiter, Mars, Venus & Mercury own zodiacal bounds (360° total)",
            ),
            FactPair(
                "Aversion & Beams",
                "Master checks whole-sign witnessing (excluding 2/6/8/12) & freedom from combustion (<8.5°)",
            ),
            FactPair(
                "5 Hylegical Points",
                "Sun • Moon • Ascendant • Lot of Fortune • Prenatal Syzygy (above-horizon luminary at Full Moon)",
            ),
        ],
        sources: &[
            "Porphyry — Introduction to the Tetrabiblos, ch. 30 (preserving Antiochus of Athens)",
            "Julius Firmicus Maternus — Mathesis, Book IV, ch. 19 (De domino geniturae)",
            "Vettius Valens — Anthologies, Book III • Paulus Alexandrinus — Introduction, ch. 36",
            "Abraham Ibn Ezra — Sefer ha-Moladot • Guido Bonatti — Liber Astronomiae • Johannes Schoener",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/antiscia-contra-antiscia",
        category: "traditions",
        title: "Antiscia & Contra-Antiscia (Solstitial & Equinoctial Reflections)",
        subtitle: "Integer-tick 180° − λ and 360° − λ ecliptic mirrors, bodily declination reflections & wheel chord overlays",
        symbol: "⇄",
        astronomy: "Because solar declination δ obeys sin(δ) = sin(ε)·sin(λ), points symmetric around the Solstice axis (90°/270°: 180° − λ, e.g. 15° Gemini <-> 15° Cancer) share identical diurnal arc length and declination; points symmetric around the Equinox axis (0°/180°: 360° − λ) share equal-opposite declinations.",
        astrology: "Antiscia ('shadow casting') function as hidden conjunctions / covert harmonies, while Contra-Antiscia function as hidden oppositions across signs of equal ascending time or equal power. PARABOLA supports both strict zodiacal antiscia and bodily mirrors corrected for planetary latitude β.",
        preparation_notes: "Toggle the Antiscia chord overlay directly on any Chart Wheel or inspect tight natal & transit mirrors in Observatory -> Antiscia.",
        keywords: &[
            "Antiscia",
            "Contra-Antiscia",
            "Solstice Axis",
            "Equinox Axis",
            "Beholding",
            "Declination",
            "Hidden Aspect",
        ],
        related_slugs: &[
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://astronomy/equinoxes-solstices-precession",
        ],
        preset_query_key: Some("observatory:antiscia"),
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "Antiscion Formula",
                "(180° − λ) mod 360° • Reflects across 0° Cancer / 0° Capricorn",
            ),
            FactPair(
                "Contra-Antiscion",
                "(360° − λ) mod 360° • Reflects across 0° Aries / 0° Libra",
            ),
            FactPair(
                "Equal Day Pairs",
                "Gemini<->Cancer • Taurus<->Leo • Aries<->Virgo • Pisces<->Libra",
            ),
        ],
        sources: &[
            "Firmicus Maternus — Mathesis, Book II (Antiscia & Sending Rays)",
            "William Lilly — Christian Astrology (Solstitial Mirror Aspects)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/mc-vs-midheaven",
        category: "traditions",
        title: "MC vs Midheaven (Degree of Culmination vs the 10th Place)",
        subtitle: "Hellenistic astrology keeps the meridian degree and the 10th whole-sign place apart",
        symbol: "MC",
        astronomy: "The MC is the point of the ecliptic crossing the local upper meridian, fixed by local sidereal time (the ARMC) and the obliquity of the ecliptic. Because signs rise in unequal times (oblique ascension), the angle between the rising degree and the MC is not a fixed 90°. It ranges widely with latitude and with which signs are rising. So the MC degree often falls in the 9th or 11th sign counted from the rising sign, and at high latitudes it can reach the 8th or 12th.",
        astrology: "In Hellenistic astrology the Midheaven (mesouranēma) is first of all a place: the 10th whole sign from the Hōroskopos, which carries action, career and reputation. The degree of culmination is a separate point. When it falls in another sign, Valens treats that sign as active and prominent for matters of action too, the MC in the 11th place being the classic case. Valens and Porphyry also divide the quadrants by degree (the method later called Porphyry houses) to judge how busy or declining a planet is, while topics stay with the whole signs. From the medieval period on, quadrant house systems made the MC the cusp of the 10th house, merging the two ideas. Most modern software follows that convention.",
        preparation_notes: "Under the Hellenistic Tradition Lens, read career and reputation from the 10th sign, and note which place the MC degree falls in. Profections and Zodiacal Releasing peak periods stay sign-based. See docs/MC_VS_MIDHEAVEN.md for the doctrine and display plan.",
        keywords: &[
            "MC",
            "Midheaven",
            "Medium Coeli",
            "Mesouranēma",
            "Culmination",
            "10th Place",
            "Whole Sign Houses",
            "Quadrant Houses",
            "Porphyry Houses",
            "Valens",
            "Oblique Ascension",
        ],
        related_slugs: &[
            "kb://houses/10",
            "kb://traditions/annual-profections",
            "kb://traditions/zodiacal-releasing",
            "kb://traditions/master-of-the-nativity",
            "kb://traditions/hellenistic-and-medieval-methods",
        ],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg"),
        nasa_id: Some("PD-1660 • Harmonia Macrocosmica"),
        nasa_credit: Some(
            "Andreas Cellarius, Harmonia Macrocosmica (Amsterdam, 1660) — Public Domain",
        ),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:Cellarius_ptolemaic_system.jpg"),
        science_facts: &[
            FactPair(
                "MC Place",
                "((sign(MC) − sign(ASC)) mod 12) + 1 • usually 9, 10 or 11",
            ),
            FactPair(
                "Set By",
                "Local sidereal time (ARMC) + obliquity of the ecliptic",
            ),
        ],
        sources: &[
            "Vettius Valens — Anthologies, Books II–III (places; the operative midheaven)",
            "Porphyry — Introduction to the Tetrabiblos, ch. 43 (quadrant division)",
            "Claudius Ptolemy — Tetrabiblos III (degree-based places of the releaser)",
            "Chris Brennan — Hellenistic Astrology: The Study of Fate and Fortune (2017), ch. 11",
        ],
    },
    // Entrance to the hidden Human Design lens: always listed; the rest of the
    // lens (knowledge_human_design.rs) appears only once the user unlocks it.
    ArticleDef {
        slug: "kb://traditions/human-design",
        category: "traditions",
        title: "Human Design (a modern synthesis)",
        subtitle: "A 1987 system that blends the I Ching, the Tree of Life, chakras and Western astrology",
        symbol: "⬡",
        astronomy: "Human Design is calculated from two moments. The first is birth. The second, called the design moment, is the instant when the Sun stood 88° of ecliptic longitude earlier than at birth, roughly three months before. For both moments the positions of the Sun, Earth (the point opposite the Sun), Moon, the lunar nodes and the planets Mercury to Pluto are taken in the tropical zodiac. The 360° wheel is cut into 64 equal gates of 5.625° each, starting at 2° Aquarius, and every gate is split into six lines of 0.9375°. Each gate belongs to one of nine centres. Two gates joined in one of 36 fixed pairs make a channel, and a centre is called defined when a complete channel touches it.",
        astrology: "Human Design is not a traditional astrology. It was introduced in 1987 by Alan Robert Krakower, who published under the name Ra Uru Hu. It combines several older systems — the 64 hexagrams of the I Ching, the Kabbalistic Tree of Life, the Hindu-Tantric chakras and Western astrological positions — with modern claims about neutrinos and genetics. None of these claims comes from the source traditions it draws on, and they are not supported by physics or biology. PARABOLA computes the positions and the bookkeeping that follows from them (gates, lines, channels, centres, the type and profile labels) and shows them on a diagram. It does not claim that the system describes a person, and it does not give advice on how to live. The Department of the Unseen offers Human Design in its spirit of unbiased exploration: as a modern system you can look at, compare and judge for yourself.",
        preparation_notes: "Human Design stays hidden until you switch its lens on. Once it is on, a Human Design view appears in the chart screen, and articles on the types, authority, centres, channels, profiles, the 64 gates and the design moment join the knowledge base. Switch it off again in this article at any time.",
        keywords: &[
            "Human Design",
            "human design",
            "bodygraph",
            "body graph",
            "gates",
            "channels",
            "centres",
            "centers",
            "generator",
            "manifesting generator",
            "projector",
            "manifestor",
            "reflector",
            "authority",
            "profile",
            "incarnation cross",
            "Ra Uru Hu",
            "I Ching",
            "modern synthesis",
        ],
        related_slugs: &["kb://traditions/sabian-symbols", "kb://bodies/sun"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Introduced", "1987, by Alan Robert Krakower (Ra Uru Hu)"),
            FactPair(
                "Design Moment",
                "Sun 88° of longitude before its birth position (≈ 88–89 days)",
            ),
            FactPair(
                "Gates",
                "64 × 5.625°, starting at 2° Aquarius; 6 lines of 0.9375° each",
            ),
            FactPair(
                "Structure",
                "9 centres • 36 channels • 13 bodies at each of 2 moments",
            ),
        ],
        sources: &[
            "Richard Wilhelm & Cary F. Baynes — The I Ching or Book of Changes (hexagram names)",
            "Lynda Bunnell & Ra Uru Hu — The Definitive Book of Human Design (2011), for the system's own rules",
        ],
    },
    // Entrance to the tarot lens: always listed; the correspondence tables
    // (knowledge_tarot.rs) appear only once the user turns the lens on.
    ArticleDef {
        slug: "kb://traditions/tarot",
        category: "traditions",
        title: "Tarot and astrology (an adjacent system)",
        subtitle: "How the 78 cards were matched to the planets, signs and 36 decans",
        symbol: "🂠",
        astronomy: "Tarot cards appear in fifteenth-century Italy as a card game. Their astrological correspondences are much later: they were worked out by the Hermetic Order of the Golden Dawn in late nineteenth-century London and written down in its manual Book T. In that scheme the 22 trumps follow the 22 Hebrew letters (three elements, seven planets, twelve signs), the numbered cards from Two to Ten fill the 36 ten-degree decans in order, each with the decan's Chaldean face lord, and the court cards cover thirty-degree spans that start at 20° of a sign. Waite and Smith's deck of 1909 and Crowley and Harris's Thoth deck both follow it, as do most modern books on the subject.",
        astrology: "Because the numbered cards follow the same face lords that PARABOLA already shows for decans, the tarot lens can tell you, for any decan, planet or sign in a chart, which card the Golden Dawn attached to it. That is the extent of it: PARABOLA cross-references the correspondences and does not draw cards, lay out spreads or interpret readings. Tarot is shown as a neighbouring system with its own history, not as part of astrology.",
        preparation_notes: "The tarot lens stays off until you switch it on here. Once it is on, the knowledge base gains tables of the Major Arcana, the 36 decan cards and the court cards, and articles on decans, signs and planets show the matching card under the Tarot lens. Switch it off again here at any time.",
        keywords: &[
            "tarot",
            "Tarot",
            "Golden Dawn",
            "Book T",
            "Major Arcana",
            "Minor Arcana",
            "court cards",
            "decans",
            "Rider-Waite-Smith",
            "Thoth",
            "correspondences",
            "adjacent system",
        ],
        related_slugs: &["kb://traditions/decans-faces", "kb://traditions/human-design"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Cards", "78: 22 trumps, 40 numbered (Ace–Ten), 16 courts"),
            FactPair("Scheme", "Hermetic Order of the Golden Dawn, Book T (c. 1888–1893)"),
            FactPair("Decan cards", "Two to Ten of each suit, by Chaldean face lord"),
        ],
        sources: &[
            "Hermetic Order of the Golden Dawn — Book T (c. 1888–1893)",
            "A. E. Waite — The Pictorial Key to the Tarot (1910)",
            "T. Susan Chang & M. M. Meleen — Tarot Deciphered (2021)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/financial-astrology",
        category: "traditions",
        title: "Financial Astrology",
        subtitle: "Market cycles and timing techniques, taught as other people's methods and never as advice",
        symbol: "📈",
        astronomy: "Merchants and bankers have consulted astrologers since antiquity, but financial astrology became a field of its own with modern exchanges. W. D. Gann (1878–1955), a cotton and stock trader, wrote of time cycles and a 'law of vibration', and wrapped much of his method in the novel The Tunnel Thru the Air (1927). Louise McWhirter's Astrology and Stock Market Forecasting (1938) tied the American business cycle to the Moon's nodes, which take about 18.6 years to travel backwards around the zodiac. Donald Bradley's Stock Market Prediction (1948) introduced the siderograph, a running sum of weighted planetary aspects. Later writers such as David Williams studied the synodic cycles of the outer planets against centuries of prices, and practitioners today apply the same tools to indices, currencies and commodities.",
        astrology: "Common techniques: first-trade and incorporation charts for exchanges and companies, the New York Stock Exchange's Buttonwood Agreement of 17 May 1792 being a favourite; the synodic cycles of the slow planets, above all Jupiter and Saturn, who meet about every 20 years; planetary stations and sign ingresses as timing points; the phases of the Moon and the position of its nodes; Gann's squares of price and time, which treat divisions of the circle such as 90°, 120°, 180° and 360° as intervals of both price and time; and Bradley's siderograph. Jyotisha practitioners add the sign changes of Jupiter and Saturn and transits through the nakshatras to the charts of nations and market indices. Writers disagree about which of these works and how well, and published tests give mixed results.",
        preparation_notes: "Please read this first. Nothing in PARABOLA is financial or investment advice. This lens teaches techniques that other people have used and written about. It does not tell you to buy, sell or hold anything, and it makes no claim that these methods work. How you use what you learn is up to you. Markets carry a real risk of loss; for decisions about your money, talk to a licensed financial adviser.",
        keywords: &[
            "financial astrology",
            "market astrology",
            "stock market",
            "W. D. Gann",
            "Gann",
            "Bradley siderograph",
            "McWhirter",
            "business cycle",
            "first-trade chart",
            "Jupiter–Saturn cycle",
        ],
        related_slugs: &["kb://bodies/jupiter", "kb://bodies/saturn", "kb://bodies/lunar-nodes", "kb://bodies/mercury"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Jupiter–Saturn conjunctions", "≈ every 19.86 years"),
            FactPair("Lunar nodes", "One backward circuit ≈ 18.6 years"),
            FactPair("Status", "Teaches techniques; never advice"),
        ],
        sources: &[
            "W. D. Gann — The Tunnel Thru the Air (1927)",
            "Louise McWhirter — Astrology and Stock Market Forecasting (1938)",
            "Donald Bradley — Stock Market Prediction (1948)",
            "David Williams — Financial Astrology (1982)",
            "L. Pesavento — A Trader's Guide to Financial Astrology",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/medical-astrology",
        category: "traditions",
        title: "Medical Astrology and the Zodiac Man",
        subtitle: "Melothesia, the old map of the signs onto the body, read as history and for personal study only",
        symbol: "⚕",
        astronomy: "The teaching that each sign governs a part of the body, called melothesia, appears in Manilius in the first century and in later astrologers such as Ptolemy and Vettius Valens. Medieval physicians learned it together with Galen's four humours, and almanacs and books of hours printed the Zodiac Man so that physicians and barber-surgeons would not bleed or cut a part of the body while the Moon was in its sign. Jyotisha has a parallel figure, the Kalapurusha, whose body runs from Aries at the head to Pisces at the feet. Nicholas Culpeper's herbal of the 1650s joined plants to planets, and modern medical astrologers such as Eileen Nauman and Judith Hill continue the practice.",
        astrology: "The usual order runs from head to foot: Aries the head and face; Taurus the neck and throat; Gemini the shoulders, arms, hands and lungs; Cancer the chest, breasts and stomach; Leo the heart and upper back; Virgo the intestines; Libra the kidneys and lower back; Scorpio the genitals and bladder; Sagittarius the hips and thighs; Capricorn the knees and bones; Aquarius the shins and ankles; Pisces the feet. The planets have their own correspondences, such as the Sun with the heart and vitality, the Moon with the body's fluids and Saturn with bones and teeth. In the plate, a late-medieval manuscript with Welsh text, each sign is drawn on the part it rules, from the ram on the head to the fishes under the feet.",
        preparation_notes: "Please read this first. This is history and symbolism, not medicine. Medical astrology is most ethically used only for your own learning and reflection. It cannot diagnose, treat or prevent anything, and it must never replace modern medicine or delay seeing a doctor. Don't use it to make health decisions for yourself or for anyone else. If you are unwell, see a qualified health professional.",
        keywords: &[
            "medical astrology",
            "Zodiac Man",
            "melothesia",
            "Kalapurusha",
            "body parts",
            "humours",
            "Culpeper",
            "decumbiture",
        ],
        related_slugs: &["kb://signs/aries", "kb://signs/pisces", "kb://bodies/moon", "kb://traditions/thema-mundi", "kb://traditions/man-of-signs"],
        preset_query_key: None,
        image_asset: Some("assets/knowledge/plates/zodiac_man.jpg"),
        nasa_id: None,
        nasa_credit: Some("Zodiac Man, late-medieval manuscript with Welsh text • CC0, Wikimedia Commons"),
        nasa_url: Some("https://commons.wikimedia.org/wiki/File:P._26_%27The_Zodiac_Man%27_a_diagram_of_a_human_body_and_astrological_symbols_with_instructions_explaining_the_importance_of_astrology_from_a_medical_perspective.jpg"),
        science_facts: &[
            FactPair("Order", "Aries at the head to Pisces at the feet"),
            FactPair("Medieval rule", "Don't cut a part while the Moon is in its sign"),
            FactPair("Status", "History and personal study; not medicine"),
        ],
        sources: &[
            "Manilius — Astronomica, book 2",
            "Claudius Ptolemy — Tetrabiblos, book III",
            "Nicholas Culpeper — The English Physitian (1652)",
            "Eileen Nauman — Medical Astrology",
            "Judith Hill — Medical Astrology (2004)",
        ],
    },
    // ── APPALACHIAN ALMANAC LORE ─────────────────────────────────────────────
    ArticleDef {
        slug: "kb://traditions/appalachian-almanac-lore",
        category: "traditions",
        title: "Appalachian Almanac Lore",
        subtitle: "Going by the signs: the Moon, the almanac on the nail, and the omens of the southern mountains",
        symbol: "🌱",
        astronomy: "In the mountain South, astrology rarely meant a birth chart. It meant the almanac: a paper calendar, often with a hole punched in one corner so it could hang on a nail in the kitchen, the barn or the smokehouse, and be taken down whenever there was a job to time. Its daily columns gave the phase of the Moon, the sign of the zodiac the Moon was passing through, sunrise and sunset, weather guesses, and lists of good days for planting, weaning, fishing or cutting hair.\n\nSeveral of those almanacs are still printed. The Old Farmer's Almanac goes back to Robert B. Thomas in 1792. Grier's Almanac, for Southern climates, began in 1807. Baer's Agricultural Almanac has come out of Lancaster, Pennsylvania since 1825, and Blum's Farmer's and Planter's Almanac, founded by the Moravian printer John Christian Blum, has come out of Salem (now Winston-Salem), North Carolina since 1828. Farmers who could not afford an almanac, or who grew up before one hung in every house, learned the signs by heart and passed them on.\n\nThe astronomy under it is simple and real. The Moon goes from new to full and back in about 29.5 days, and it moves through the twelve signs of the tropical zodiac in about 27.3 days, spending roughly two and a half days in each. Almanacs count the signs from the spring equinox, as Western astrology does, so the Moon's sign in the almanac is usually about one constellation off from the stars actually behind it, because of the slow shift of the equinoxes.",
        astrology: "Folklorists describe the mountain tradition as electional folk astrology: picking a good time rather than reading a life. It rests on two layers that are read together. The first is the phase, whether the Moon is in the 'light' or increase (new to full) or the 'dark', old or decrease (full to new). The second is the sign, which almanacs show through the Man of Signs, a figure of the body with each sign placed on the part it rules. 'The signs are in the feet' means the Moon is in Pisces.\n\nWith these two layers families timed planting, harvesting, canning and kraut-making, butchering and castrating, weaning calves and babies, setting fence posts, laying shingles, cutting timber and brush, making soap, cutting hair, and even pulling teeth. The details differ from one family and one almanac to the next, and they often contradict each other; that variety is part of the record, not a mistake in it.\n\nAround that core sit the omens: rings around the Moon that count the days to rain, the new Moon seen over the right or left shoulder, falling stars, comets and northern lights read as signs of war, and weather signs from woolly worms to katydids. Alongside them run the healing gifts of the granny women and charmers, and, in Black communities of the same counties, the timing rules of conjure.\n\nScholars trace four strands braided together: the English and Ulster Scots (Scotch-Irish) settlers who came down the Great Wagon Road in the 1700s; the Pennsylvania Germans, with their printed almanacs and Braucherei healing; African American hoodoo and rootwork; and the Cherokee, whose plant and sky knowledge settlers used with little credit. Gerald Milnes argues that almanac astrology faded in England and New England after the mid-1600s under ridicule, yet stayed in everyday use in the mountains three centuries later.",
        preparation_notes: "This section records what mountain families have taught and believed. It is folklore and history, presented with respect for the people who kept it, not a claim that the Moon's sign changes how a crop grows. Some practices it mentions, such as old cures, castration timing or death omens, are history only and never advice.",
        keywords: &[
            "Appalachia",
            "Appalachian folklore",
            "planting by the signs",
            "going by the signs",
            "almanac",
            "Old Farmer's Almanac",
            "Blum's Almanac",
            "Grier's Almanac",
            "Baer's Almanac",
            "folk astrology",
            "Man of Signs",
            "Foxfire",
        ],
        related_slugs: &[
            "kb://traditions/planting-by-the-signs",
            "kb://traditions/man-of-signs",
            "kb://traditions/appalachian-omens",
            "kb://traditions/granny-women-and-conjure",
            "kb://traditions/cherokee-sky-lore",
            "kb://traditions/medical-astrology",
            "kb://stargazing/moon-for-observers",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Synodic month", "≈ 29.53 days, new Moon to new Moon"),
            FactPair("Moon in each sign", "≈ 2.5 days (27.3 days for all twelve)"),
            FactPair("Oldest almanac still printed", "Old Farmer's Almanac, 1792"),
            FactPair("Kind of astrology", "Electional: choosing the time for a job"),
        ],
        sources: &[
            "Sarah L. Hall — Sown in the Stars: Planting by the Signs (University Press of Kentucky, 2023)",
            "Gerald C. Milnes — Signs, Cures, & Witchery: German Appalachian Folklore (University of Tennessee Press, 2007)",
            "Eliot Wigginton, ed. — The Foxfire Book (1972), 'Planting by the Signs'",
            "Patrick W. Gainer — Witches, Ghosts and Signs: Folklore of the Southern Appalachians (1975)",
            "Wayland D. Hand, ed. — The Frank C. Brown Collection of North Carolina Folklore, vols. 6–7 (1961, 1964)",
            "Daniel L. Thomas & Lucy B. Thomas — Kentucky Superstitions (1920)",
            "Berea College Special Collections — oral histories of sign planting in Kentucky (2018–19)",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/planting-by-the-signs",
        category: "traditions",
        title: "Planting by the Signs",
        subtitle: "The Moon's phase and sign as an Appalachian calendar for planting, harvest and farm work",
        symbol: "🌽",
        astronomy: "Planting by the signs times garden and farm work by two things an almanac prints for every day: the phase of the Moon and the zodiac sign the Moon is passing through. The phase changes over a 29.5-day cycle. The sign changes about every two and a half days, so in one month the Moon passes through every sign at least once, and a gardener can usually find a suitable day within a week or two.\n\nThe practice is old. Greek and Roman farming writers already advised sowing and felling by the Moon, and medieval and Renaissance almanacs joined that advice to the signs of the zodiac. German and British settlers brought it to the mountains, where printed almanacs kept it alive. In 2018–19 the folklorist Sarah L. Hall recorded Kentucky gardeners across several counties who still plant, harvest, can and butcher by the signs, and her book Sown in the Stars (2023) is the best modern account.\n\nControlled trials of Moon planting are few, and none has shown an effect that farm scientists accept. Experienced sign planters are often careful, observant gardeners anyway, a point the tradition itself makes.",
        astrology: "The phase rule. Crops that bear above ground, such as beans, corn, squash and greens, are planted while the Moon is waxing, 'in the light of the Moon'. Crops that grow below ground, such as potatoes, onions and turnips, go in while it is waning, 'in the dark of the Moon'. The last few nights before the new Moon are the 'dark nights'. Many families refuse to plant on the new Moon itself or on any day the Moon changes quarter, and they keep the fourth quarter for turning sod, pulling weeds and clearing ground.\n\nThe sign rule. The water signs Cancer, Scorpio and Pisces are the most fruitful; Cancer is often called the best of all. Taurus, Libra and Capricorn are fair, good for roots and hardy crops. Aries, Gemini, Leo, Virgo, Sagittarius and Aquarius are barren: days for weeding, cutting brush, killing pests and other work you want to stay done. Leo, the heart, is usually the most barren, and the heart and the head (Aries) are 'death signs' in which nothing should be transplanted. Virgo, 'the flowers' or 'the bowels', gets two warnings: crops planted there flower themselves out without bearing, or rot as food rots in the bowels.\n\nCrop lore. Corn planted on the new Moon was said to grow tall with small ears near the top, and on the old Moon shorter with fuller ears; corn planted in Leo grew a hard stalk and small ears. Potatoes on a dark Moon made fewer vines and more potatoes. Some families planted beans and other climbers in Gemini, the arms, so they would reach, even though most lists call Gemini barren; others said Gemini, the twins, gave cucumbers in pairs. Flowers went in under Libra. Greens planted on a new Moon were said to bolt to seed. Pennsylvania Germans put peas and potatoes in on the increase, against the rule that roots go in on the waning Moon.\n\nThe rest of the farm. Apples and pears picked on the old Moon were said to bruise and dry rather than rot. Kraut made on the decrease, or beets pickled with the signs in the bowels, would spoil. Hay cut on the old Moon dried faster, and wood cut on the new Moon hissed with sap in the fire. Fence posts set and shingles laid in the dark of the Moon stayed down instead of heaving and curling, and digging a post hole while the Moon was growing left extra dirt that would not go back in. Brush cut in a barren sign on the right day was said never to sprout again. Grafting went in the first or second quarter, in a fruitful sign. A painter waited for a dry, barren sign like Aries or Leo, and a builder laid foundations in Capricorn.\n\nThe rules conflict. One family plants potatoes when the signs are in the feet, another refuses because the potatoes will grow knobby 'toes'. Soap had to be made on the increase, on the full Moon, in the dark of the Moon, or never on the decrease, depending on who was asked. Folklorists record each version where it was found and do not choose between them.",
        preparation_notes: "Read this as a living folk tradition, set down from published collections and from gardeners who still follow it. PARABOLA describes what people teach; it does not claim the Moon's sign changes a harvest. Almanacs and families disagree, and that disagreement is recorded here on purpose.",
        keywords: &[
            "planting by the signs",
            "Moon planting",
            "gardening by the Moon",
            "light of the Moon",
            "dark of the Moon",
            "fruitful signs",
            "barren signs",
            "almanac",
            "Appalachia",
            "Foxfire",
            "Sown in the Stars",
        ],
        related_slugs: &[
            "kb://traditions/appalachian-almanac-lore",
            "kb://traditions/man-of-signs",
            "kb://traditions/appalachian-omens",
            "kb://lunations/new-moon",
            "kb://lunations/full-moon",
            "kb://lunations/waning-crescent",
            "kb://traditions/panchanga-muhurta",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Above-ground crops", "Waxing Moon, 'in the light'"),
            FactPair("Root crops", "Waning Moon, 'in the dark'"),
            FactPair("Fruitful signs", "Cancer, Scorpio, Pisces (then Taurus, Libra, Capricorn)"),
            FactPair("Barren signs", "Aries, Gemini, Leo, Virgo, Sagittarius, Aquarius"),
            FactPair("Evidence", "No effect accepted by agronomists"),
        ],
        sources: &[
            "Sarah L. Hall — Sown in the Stars: Planting by the Signs (University Press of Kentucky, 2023)",
            "Eliot Wigginton, ed. — The Foxfire Book (1972), 'Planting by the Signs'",
            "Foxfire students — Foxfire 4 (1977), gardening and weather signs",
            "Gerald C. Milnes — Signs, Cures, & Witchery: German Appalachian Folklore (2007)",
            "Wayland D. Hand, ed. — The Frank C. Brown Collection of North Carolina Folklore, vol. 6 (1961)",
            "A. F. Seward — Planting, Harvesting and Surgical Operations According to the Signs (1920)",
            "Patrick W. Gainer — Witches, Ghosts and Signs (1975)",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/colours-of-the-signs-and-planets",
        category: "traditions",
        title: "Colours of the Signs and Planets",
        subtitle: "From Lilly's horary colours and Varāhamihira's signs to the Golden Dawn's King Scale, and the palette PARABOLA draws from a chart",
        symbol: "🎨",
        astronomy: "Colours you can see. The planets do have colours of their own, and observers have described them since antiquity. Mars looks orange-red because the dust on its surface is rich in iron oxide. Jupiter and Saturn shine cream to pale gold, Venus a hard, brilliant white, and Mercury, always low in twilight, takes whatever tint the thick air near the horizon lends it. The Moon is grey-white, and turns copper or brick-red in a total lunar eclipse, when the only light reaching it is sunlight bent through Earth's atmosphere.\n\nStar colours are temperatures. A star's colour reports how hot its surface is. Cool red giants such as Antares and Aldebaran sit around 3,500 to 4,000 kelvin, the Sun near 5,800, and blue-white stars such as Rigel and Spica well above 10,000. Older writers read the same differences as temperament: Agrippa, following earlier authors, taught that the nature of a fixed star can be judged by comparing its colour with the planets'.\n\nColours you cannot see. The signs have no colour in the sky. A sign is a 30° stretch of the ecliptic, not a glowing region, and the constellations behind it are scattered stars of every hue. Every list of sign colours is therefore a symbolic system, built from rulerships, elements, seasons or the order of the circle itself. That is why the lists below disagree so freely: they follow different logics, not different observations.",
        astrology: "The planets' colours. The working tradition gave each planet a colour and used it literally. In William Lilly's Christian Astrology (1647) Saturn signifies black; Jupiter green, spotted or ash-coloured; Mars red; the Sun saffron or a sandy tawny; Venus white; Mercury mixed and changeable colours; and the Moon white. A horary astrologer used these to describe a thief's coat, a strayed horse or the complexion of someone asked about, blending the significator's colour with the colour of the house and the sign it stands in. Indian practice ties planetary colours to remedies: in Parāśara's rites for appeasing a graha, cloth and flowers of that planet's colour are offered.\n\nThe houses' colours. Arabic authors passed a list of house colours to the Latin West through al-Qabīsī (Alchabitius), and it reappears in Agrippa, Lilly and their successors. Its pattern is easy to see once noticed: houses the same distance above and below the horizon share a colour. The 1st is white; the 2nd and 12th green; the 3rd and 11th yellow or saffron; the 4th and 10th red; the 5th and 9th honey-coloured or white; the 6th and 8th black; and the 7th dark. Abū Maʿshar gives a version of the scheme in which the Ascendant itself is a livid colour, and individual authors vary at the edges: Lilly makes the 10th red and white and the 9th green and white.\n\nThe signs in the English tradition. John Blagrave's Introduction to Astrology (1682) and James Wilson's Complete Dictionary of Astrology (1819) preserve the older European list: Aries white with some red, Taurus white mixed with citrine, Gemini white and red, Cancer green or russet, Leo red or a yellowish green, Virgo black flecked with blue, Libra black, deep crimson or tawny, Scorpio brown, Sagittarius yellow or green (olive in Wilson), Capricorn black, russet or a swarthy brown, Aquarius sky blue, and Pisces green in Blagrave but a glistening white in Wilson. These are mixed, earthy colours, meant for describing people and things rather than for decoration.\n\nThe signs in Jyotiṣa. Varāhamihira's Bṛhajjātaka, from the sixth century, gives an entirely different list: Aries red, Taurus white, Gemini the green of a parrot, Cancer the pale rose of the pāṭalī flower, Leo black and white, Virgo many-coloured, Libra black, Scorpio golden, Sagittarius the tawny colour of rice husk, Capricorn white with red, Aquarius the brown of a mongoose and Pisces the colour of a fish. He uses them to describe a newborn or a stolen object, and he warns against reading a person's skin colour from the Moon's sign: there are no parrot-coloured people, he observes, so country, climate and family must be weighed first.\n\nColour as a remedy. Modern Vedic astrologers make colour a remedy. David Frawley's Ayurvedic Astrology recommends surrounding yourself with a planet's colour to strengthen it, prefers clear, pure shades, which are said to raise a planet's higher side, over coarse and muddy ones, and advises bright surroundings for people dominated by dark planets such as Saturn and Rāhu. Lal Kitab remedies use colour too, down to the colour of the floor in a particular room.\n\nThe Golden Dawn's King Scale. The Hermetic Order of the Golden Dawn, founded in London in 1888, gave colours to the spheres and paths of the Qabalistic Tree of Life in four scales, one for each of the four worlds, and Aleister Crowley printed the tables in Liber 777 (1909). The first of them, the King Scale, is the one usually quoted for the signs, and it differs from every older list in one respect: it is a colour wheel. Beginning from Aries' scarlet, the signs step evenly through red-orange (Taurus), orange (Gemini), amber (Cancer), greenish yellow (Leo), yellowish green (Virgo), emerald (Libra), green-blue (Scorpio), blue (Sagittarius), indigo (Capricorn) and violet (Aquarius) to crimson or ultraviolet (Pisces). The planets take the colours of their paths: Mercury yellow, the Moon blue, Venus emerald, the Sun orange, Mars scarlet, Jupiter violet and Saturn indigo or blue-violet; the elements are fire scarlet, water blue, air pale yellow and earth olive, citrine and russet. Ceremonial magicians still use these colours for altar cloths, candles and visualisation, and tarot designers paint them into decks such as the Thoth. Colours that face each other across the wheel, such as red and green or yellow and violet, are called flashing colours, because they seem to vibrate side by side.\n\nModern popular lists. Twentieth-century books often derive a sign's colour from its ruler, so that Aries and Scorpio both come out red under Mars. C. Aq. Libra's list of 1917 is typical (Aries red, Taurus blue, Gemini yellow, Leo golden, Aquarius indigo, Pisces silvery blue), and he refused to blend the colour of a sign with that of the Sun or Moon in it, since deciding which influence wins takes knowledge of the person rather than a formula. Magazine 'lucky colours' descend from lists like his, and they rarely agree with one another.\n\nDissenting voices. Not every master trusted colour as evidence. Abū Maʿshar rejected the old argument that a planet's colour reveals its elemental nature by analogy with the colours of the four humours. In the nineteenth century George Broughton answered the astronomer Richard Proctor, who had claimed that ancient astrology rested on nothing more than the colours of the planets, by pointing to what the ancient books actually teach.\n\nHow PARABOLA's zodiac palette works. The Chart colours screen builds a palette from a birth chart on the King Scale, because a scale that runs evenly round the colour wheel gives every chart a balanced set of colours. The Rising sign leads (the Sun, when the birth time is unknown), followed by the Sun, Moon, Venus and Mars, each in the colour of its sign and in a tone of its own, so two planets in one sign still differ. The four element colours follow the scale's elements and grow deeper the more planets a chart has in that element. The palette can become the app's theme, checked for readable contrast, or colour the elements on every wheel. It is a design built on a tradition, not a reading: the choice of scale is ours, and any of the older lists would give a different palette.",
        preparation_notes: "Colour correspondences are symbolic systems from different centuries and schools, and they contradict one another by design rather than by error. Lilly's and Varāhamihira's colours were working tools for describing people and things in horary and natal judgement; the King Scale belongs to nineteenth-century ceremonial magic; magazine lucky colours are modern. None of them describes what the planets look like through a telescope, and PARABOLA's palette is an aesthetic use of one of them.",
        keywords: &[
            "zodiac colors",
            "zodiac sign colors",
            "astrology colours",
            "planet colors",
            "colours of the signs",
            "colors of the houses",
            "King Scale",
            "Golden Dawn colors",
            "Liber 777",
            "flashing colours",
            "lucky colours",
            "horary colours",
            "zodiac palette",
            "chart colours",
        ],
        related_slugs: &[
            "kb://traditions/tarot",
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://astronomy/fixed-stars-and-proper-motion",
            "kb://bodies/mars",
            "kb://bodies/moon",
            "kb://signs/aries",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Why Mars is red", "Iron-oxide dust on its surface"),
            FactPair("Red star", "Antares, about 3,500 K"),
            FactPair("Blue-white star", "Spica, over 20,000 K"),
            FactPair("Moon in a total eclipse", "Copper red: sunlight bent through Earth's air"),
            FactPair("Sign colours in the sky", "None; every list is symbolic"),
            FactPair("King Scale in print", "Crowley, Liber 777 (1909)"),
        ],
        sources: &[
            "William Lilly — Christian Astrology (1647)",
            "John Blagrave — Introduction to Astrology (1682)",
            "James Wilson — A Complete Dictionary of Astrology (1819), as given in Nicholas deVore, Encyclopedia of Astrology (1947)",
            "Varāhamihira — Bṛhajjātaka, ch. 1, tr. N. Chidambaram Iyer (1885)",
            "Parāśara — Bṛhat Parāśara Horā Śāstra",
            "Abū Maʿshar — The Great Introduction to Astrology, ed. and tr. Keiji Yamamoto and Charles Burnett (2019)",
            "Heinrich Cornelius Agrippa — Three Books of Occult Philosophy (1533)",
            "Aleister Crowley — Liber 777 (1909)",
            "Benjamin N. Dykes and Jayne B. Gibson — Astrological Magic: Basic Rituals and Meditations (2012)",
            "T. Susan Chang and M. M. Meleen — Tarot Deciphered (2021)",
            "Michael Erlewine — How to Use Astrology",
            "C. Aq. Libra — Astrology, Its Technics and Ethics (1917)",
            "David Frawley — Ayurvedic Astrology (2005)",
            "George C. Broughton — Elements of Astrology (1898)",
            "H. L. Cornell — Encyclopaedia of Medical Astrology (1933)",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/jewish-and-kabbalistic-astrology",
        category: "traditions",
        title: "Jewish and Kabbalistic Astrology",
        subtitle: "Mazal in the Talmud, the letters of Sefer Yetzirah, Ibn Ezra and Maimonides, and how the Kabbalists read the sky",
        symbol: "✡",
        astronomy: "The sky and the calendar. Jewish time is kept by the Moon and corrected by the Sun. Months begin with the new Moon, and because twelve lunar months fall about eleven days short of a solar year, a thirteenth month is added in seven years out of every nineteen, so that Passover stays in spring. Nineteen solar years and 235 lunar months agree to within about two hours, the same cycle the Greeks named after Meton. The month was once declared when witnesses had seen the first crescent; the calendar in use today is calculated.\n\nNightfall and the Sun. A day begins at evening, and by custom the Sabbath ends when three stars can be seen. Once in 28 years comes Birkat ha-Chammah, the blessing of the Sun, when by the traditional reckoning of the Sun's year, 365¼ days, the Sun returns to its place at the Creation on the same weekday and at the same hour. It was last said on 8 April 2009, and falls next on 8 April 2037. The real tropical year is about eleven minutes shorter than 365¼ days, so this date now comes well after the equinox it once marked.",
        astrology: "An old argument. Jewish teachers have never agreed about astrology. Few doubted that the stars mean something; the question was whether they rule a people bound to God. The Hebrew Bible warns against worshipping the host of heaven, and Jeremiah (10:2) tells Israel not to be dismayed at the signs of the heavens. Yet it has no separate word for astrology, and later astrologers could argue that their art was never named among the things forbidden.\n\nScrolls and mosaics. Among the Dead Sea Scrolls are an Aramaic text that follows the Moon through the signs and reads omens from thunder (4Q318), and another that links the shape of a person's body to their birth and mentions the foot of the Bull (4Q186). Centuries later, synagogues in the Galilee and beyond laid the zodiac on their floors. At Hammat Tiberias, in the fourth century, and Beth Alpha, in the sixth, the twelve signs with Hebrew names circle the Sun in his chariot, with the four seasons in the corners. What the pictures meant there, whether calendar, cosmos or prayer, is still debated.\n\nMazal. In the Talmud, mazal means a constellation or planet, and so the fortune that comes through it; 'mazal tov' began as a wish for a good star. The chief discussion is in tractate Shabbat 156a–b. It describes people born on each day of the week, then a reply that the planet of the hour counts, not the day: one born under the Sun will be radiant and self-reliant, under Venus rich and amorous, under Mercury bright and wise, under the Moon changeable, under Saturn frustrated in their plans, under Jupiter just, under Mars a shedder of blood, who may become a surgeon, a slaughterer or a circumciser. Then the rabbis divide. Rabbi Hanina says that mazal makes wise and makes rich, and that Israel too has a mazal. Rabbi Yohanan answers that Israel has none. Stories follow of people whose foretold fate was turned aside by charity and good deeds. Elsewhere (Mo'ed Katan 28a) Rava says that length of life, children and livelihood depend on mazal and not on merit.\n\nLetters that made the world. Sefer Yetzirah, the Book of Formation, is a short and very old Hebrew work of uncertain date. It teaches that God created the world through ten sefirot and the twenty-two letters. Three 'mother' letters stand for air, water and fire, seven 'double' letters for the planets and the days of the week, and twelve 'simple' letters for the signs, the months and parts of the body: He forms Aries and the month of Nisan, Vav Taurus and Iyar, and so on to Qof, Pisces and Adar. The letters of the signs are the same in the standard versions. Those of the planets are not: the surviving texts and their editors give several different lists, so any table of planets and Hebrew letters is one version among several.\n\nThe medieval astrologers. Jews stood at the centre of the art in the Middle Ages. Māshāʾallāh, who helped choose the moment for the founding of Baghdad in 762, was a Jew from Basra. Abraham bar Hiyya of Barcelona (died about 1136) read the history of the world, and the coming of the Messiah, in the great conjunctions of Jupiter and Saturn. Abraham ibn Ezra (about 1089–1167), poet, grammarian and Bible commentator, wrote the first broad set of astrological textbooks in Hebrew while travelling through Italy, France and England. His Beginning of Wisdom, finished in 1148, was still being translated and studied centuries later. Levi ben Gerson, known as Gersonides (1288–1344), who wrote the first known description of the cross-staff for measuring angles in the sky, held that the stars shape human affairs but that reason and choice can overcome them.\n\nThe great critic. Maimonides (1138–1204) rejected all of it. In a letter to the sages of southern France, dated 1194 or 1195, he says that he had read widely in astrology and found no science in it. A person should believe only what can be proved by reason, perceived by the senses or received from the prophets and the righteous, and the Talmud's sayings about the stars are the views of a few or are meant as parable. Before him Judah Halevi, in the Kuzari, had also set Israel's direct bond with God above the arts of the astrologers. Much of later Jewish law took a middle path: do not consult astrologers, but do not act against a danger you have learned of.\n\nThe Kabbalists. From the twelfth century the Kabbalists of Provence and Spain drew the sefirot as a living order of divine qualities, later pictured as a tree. The Zohar, which appeared in Spain around 1280, says that everything depends on mazal, even the Torah scroll in the ark. Kabbalists read the months, signs, letters and tribes of Israel together, and several systems pair the seven lower sefirot with the seven planets. They do not all pair them the same way. The common saying that Israel stands 'above the zodiac' is taken in this tradition to mean that a person can rise by prayer, charity and Torah above what the stars incline.\n\nThe Qabalah of the magicians. The Tree of Life in most modern astrology and tarot books comes by another road. Christian scholars of the Renaissance took up Kabbalah for their own purposes, and in the nineteenth century the Hermetic Order of the Golden Dawn assigned the planets, signs and tarot trumps to the letters and the paths of the Tree in its own way. Its table is influential and useful to know, but it is a modern Western system, and its planets do not match the traditional Jewish lists.",
        preparation_notes: "This article reports what Jewish texts and teachers have said, including those who opposed astrology; it does not rule on Jewish law or practice. Dates of early works, above all Sefer Yetzirah, are uncertain, and versions of its text differ. Where 'Kabbalah' in a modern astrology book means the Golden Dawn's system, the article says so.",
        keywords: &[
            "Jewish astrology",
            "Hebrew astrology",
            "Kabbalistic astrology",
            "Kabbalah",
            "Qabalah",
            "mazal",
            "mazel tov",
            "mazalot",
            "Sefer Yetzirah",
            "Zohar",
            "Tree of Life",
            "sefirot",
            "Talmud",
            "Abraham ibn Ezra",
            "Maimonides",
            "Hebrew letters and zodiac signs",
            "Birkat ha-Chammah",
            "synagogue zodiac mosaic",
        ],
        related_slugs: &[
            "kb://cycles/great-conjunction",
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://traditions/the-magi-and-the-star-of-bethlehem",
            "kb://signs/aries",
            "kb://bodies/moon",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Calendar", "Lunar months, solar year; 7 leap months in 19 years"),
            FactPair("Next blessing of the Sun", "8 April 2037"),
            FactPair("Hammat Tiberias zodiac", "4th century CE"),
            FactPair("Beth Alpha zodiac", "6th century CE"),
            FactPair("Ibn Ezra, Beginning of Wisdom", "1148"),
            FactPair("Maimonides' letter on astrology", "1194 or 1195"),
        ],
        sources: &[
            "Hebrew Bible — Deuteronomy 4:19; Jeremiah 10:2",
            "Babylonian Talmud — Shabbat 156a–b; Mo'ed Katan 28a; Berakhot 59b",
            "Dead Sea Scrolls — 4Q186 and 4Q318",
            "Sefer Yetzirah, translated by W. Wynn Westcott (1893)",
            "Judah Halevi — The Kuzari, translated by Hartwig Hirschfeld (1905)",
            "Abraham ibn Ezra — The Beginning of Wisdom (1148)",
            "Moses Maimonides — Letter on Astrology; The Guide for the Perplexed, translated by M. Friedländer (1904)",
            "Zohar III, 134a",
            "Christian D. Ginsburg — The Kabbalah: Its Doctrines, Development, and Literature (1865)",
            "Matityahu Glazerson — Above the Zodiac: Astrology in Jewish Thought (1997)",
            "The Astrology Podcast, episode 310 — Ancient Jewish Views on Astrology",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/the-magi-and-the-star-of-bethlehem",
        category: "traditions",
        title: "The Magi and the Star of Bethlehem",
        subtitle: "Who the wise men of Matthew's Gospel were, the sky omens they followed, and the astrology they would have practised",
        symbol: "⭐",
        astronomy: "The whole story comes from twelve verses of the Gospel of Matthew (2:1–12), probably written in the 80s CE. Magi 'from the east' arrive in Jerusalem in the reign of Herod the Great, saying they have seen the star of a newborn king of the Jews 'at its rising'. Herod's priests and scribes point them to Bethlehem from a prophecy in Micah; the star goes ahead of them and stops over the place where the child is; they offer gold, frankincense and myrrh, and a dream sends them home by another road. Mark has no birth story, Luke has angels and shepherds but no star, and John has neither. Matthew never says there were three Magi, or that they were kings, and never names them.\n\nThe timing turns on Herod's death, which followed a lunar eclipse mentioned by the historian Josephus. Most historians take it to be the partial eclipse of 13 March 4 BCE, and so place the birth around 7–4 BCE, since Herod ordered the killing of Bethlehem's boys aged two and under to match the time the Magi had given him. A minority prefer the total eclipse of 10 January 1 BCE, which moves the window to about 3–2 BCE. Every astronomical theory of the star depends on which chronology it accepts.\n\nSeveral astronomical candidates have been proposed. Johannes Kepler, who had watched the great conjunction of Jupiter and Saturn in 1603 and then the bright supernova of 1604, proposed that the star was the triple conjunction of the same two planets in Pisces in 7 BCE, when they met three times in one year, perhaps with a new star beside them. Babylonian scribes predicted that conjunction: an almanac tablet for 7/6 BCE, published by Abraham Sachs and Christopher Walker in 1984, sets out the planets' movements for the year. Michael Molnar (1999) argued for 17 April 6 BCE, when Jupiter was rising as a morning star in Aries and the Moon passed in front of it, with the Sun and Saturn also in Aries, the sign Ptolemy assigns to Judaea; coins of Antioch showing a ram looking back at a star support his reading. Colin Humphreys (1991) and Mark Matney (2025) point to a 'broom star', a comet, which the Chinese Han shu records in the spring of 5 BCE as visible for more than seventy days; Matney shows how a comet passing close to Earth could seem to hang over one place for a while. Ernest Martin (1991) favoured the close meetings of Jupiter and Venus in 3–2 BCE and Jupiter's repeated passes by Regulus, the king star of Leo, which need the later date for Herod. Novae have been proposed too.\n\nNo ordinary object fits the story neatly. A star that leads travellers south from Jerusalem and then halts over one house is not how anything in the sky behaves: every star and planet rises and sets with the turning Earth. In December 2026 the physicist Aaron Adair published an analysis in npj Heritage Science that modelled 529 million possible orbits and found no natural object matching Matthew's description. Other astronomers, Matney and Bradley Schaefer among them, answered that his reading of the text is too literal. The phrases themselves may be astrological rather than navigational, and that is where the Magi's own art comes in.",
        astrology: "Magos is a Persian word. Herodotus names the Magi as one of the six tribes of the Medes, a hereditary priesthood that interpreted dreams and presided over sacrifice. By Roman times the word meant the priests of the Persian, Zoroastrian religion, and more loosely any learned easterner skilled in the stars, dreams and ritual; it is the root of 'magic', and the Acts of the Apostles uses it for two sorcerers. Matthew uses it with respect. Early Christian writers already disagreed about where his Magi came from: Persia, as Clement of Alexandria and John Chrysostom thought; Babylon, home of the most advanced astronomy of the age; or Arabia, as Justin Martyr held, since gold, frankincense and myrrh were Arabian trade goods. In the first century 'Chaldean' and 'magus' were both everyday words for an astrologer.\n\nThe astrology of Babylon was a science of omens, not of personal psychological influence in the modern sense. For centuries scribes watched the sky every night, logged what they saw in the astronomical diaries, and read it against the great omen series Enūma Anu Enlil, whose concern was the king and the land rather than private lives. An eclipse could foretell a king's death, though if clouds hid it from the king's city the danger was thought to pass. By the first century BCE these scribes could also predict planetary phenomena years ahead from known cycles, which is exactly what the 7/6 BCE almanac does. A magus trained in this tradition would expect the sky to announce a king, and would treat a planet's first reappearance before dawn, its station or its meeting with another planet as a message.\n\nThe Magi also lived as a second kind of astrology was being born. The oldest known birth horoscopes are Babylonian cuneiform tablets from 410 BCE, and in the last two centuries before Jesus the Greek-speaking world turned that practice into horoscopic astrology, with signs, houses, aspects and the Ascendant, written down under the names of Nechepso and Petosiris. Augustus published his own nativity, and Thrasyllus served as astrologer to the emperor Tiberius. Horoscopic astrology was only about a century old in the years Matthew describes, and it was the fashion of courts, where rulers used their charts to show their right to rule. Its practitioners wrote in the same Koine Greek as the New Testament and shared its technical words.\n\nThe key phrase in Matthew, en tē anatolē, is usually translated 'in the east', but anatolē is also the astrologers' word for a rising, and in Greek astrological texts it most often means a heliacal rising: the morning a planet first reappears from the Sun's glare before dawn. Many modern Bibles now print 'at its rising'. In Greek, 'star' (astēr) is also the everyday word for a planet. Read with an astrologer's ear, 'we saw his star at its rising' sounds like 'we saw his planet make its heliacal rising'. The star that 'stood over' the place may echo a planet's station, when it seems to stop before turning retrograde, or its culmination at the Midheaven. Whether Matthew meant these words technically is debated, but his first readers could have heard them that way.\n\nTo send foreigners to Jerusalem asking after a king, a sign had to say three things: a king, of the Jews, now. Jupiter was the planet of kings, and Ptolemy's geography of the zodiac, compiled in the second century from older material, puts Judaea under Aries, which is the basis of Molnar's reading. A later school, the astrology of great conjunctions, read the twenty-year meetings of Jupiter and Saturn as the turning points of history and the signs of new religions. David Pingree traced it to Persian astrologers of the Sasanian era, and Māshāʾallāh and Abū Maʿshar made it famous, so it probably comes too late for the Magi themselves, though it is the lens through which Kepler and many Christian astrologers read the Nativity. Jewish hope supplied the rest. Balaam's prophecy that 'a star shall come out of Jacob' (Numbers 24:17) was read as messianic at Qumran, and the leader of the revolt of 132 CE took the name Bar Kokhba, 'son of the star'. Zoroastrian teaching, for its part, expected world saviours, the Saoshyants, born at the turning of the ages. The likeliest picture combines these threads: sky-watchers trained in Babylonian omens and the new horoscopy, who knew Jewish prophecy from the large Jewish community of Babylon.\n\nMatthew sets the Magi against Herod. Foreign star-readers recognise the true king of the Jews while the reigning king, who held that title from Rome, plots to kill him. The scene recalls Pharaoh and the infant Moses, and the gifts answer Psalm 72 and Isaiah 60, where kings of distant lands bring gold and incense. In a world where rulers proved their legitimacy with their stars, astrologers were witnesses that outsiders would believe, and here the sky itself announces Jesus. The Magi also nearly lead Herod to the child, which is why the dream sends them home another way.\n\nAs Christianity turned against astrology over fate and free will, its writers reworked the scene. Ignatius of Antioch, early in the second century, described a star outshining all others whose appearance put an end to magic. Origen thought it a comet. John Chrysostom argued that no natural star could single out one house, so it must have been an unseen power taking the look of a star. Tertullian held that astrology had been permitted only until the Gospel came. Some later preachers read the Magi's other road as a turning away from astrology, a meaning the text itself does not support. Meanwhile legend grew: three Magi from the three gifts; kings from the psalms; names first found in a chronicle of about 500 that survives in a Latin translation, the Excerpta Latina Barbari, which became Caspar, Melchior and Balthasar; relics enshrined in Cologne since 1164; the feast of Epiphany on 6 January; and Giotto's Adoration in Padua, painted around 1305, whose star is a comet drawn after Halley's return of 1301.\n\nThe Nativity is the one place in the Gospels where astrologers appear, and they are on the side of the angels. Whatever happened in the sky over Judaea, Matthew chose star-wise foreigners to recognise Jesus first, and Christian astrologers from Theophilus of Edessa to William Lilly and Johannes Kepler took the scene as their charter. Epiphany customs such as chalking the year and the Magi's initials above a door still carry a trace of that blessing of the sky.",
        preparation_notes: "This article describes history and texts; it takes no side on the truth of the Gospel or on any faith. Nobody knows what, if anything, the Magi saw, and the chronology of the Nativity is uncertain by several years. Each theory of the star is given with its proponent and its weak points, and where Christian tradition and historical scholarship differ, both are reported.",
        keywords: &[
            "Star of Bethlehem",
            "Magi",
            "Three Wise Men",
            "Three Kings",
            "were the wise men astrologers",
            "Christmas star",
            "Christmas astrology",
            "Epiphany",
            "Matthew 2",
            "Nativity",
            "Jupiter Saturn conjunction 7 BC",
            "Michael Molnar",
            "Kepler Star of Bethlehem",
            "Bible and astrology",
            "heliacal rising",
            "Caspar Melchior Balthasar",
        ],
        related_slugs: &[
            "kb://cycles/great-conjunction",
            "kb://comets/comet",
            "kb://comets/halleys-comet",
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://traditions/thema-mundi",
            "kb://bodies/jupiter",
            "kb://argumentarium/the-bible-forbids-astrology",
            "kb://argumentarium/the-magi-gave-up-astrology",
            "kb://argumentarium/nothing-in-the-sky-matches-the-star",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Source", "Matthew 2:1–12 only"),
            FactPair("Herod's death", "4 BCE (most), 1 BCE (some)"),
            FactPair("7 BCE", "Jupiter–Saturn triple conjunction in Pisces"),
            FactPair("6 BCE", "Moon passes Jupiter in Aries, 17 April (Molnar)"),
            FactPair("5 BCE", "Chinese 'broom star', seen 70+ days"),
            FactPair("3–2 BCE", "Jupiter–Venus and Jupiter–Regulus conjunctions"),
            FactPair("'At its rising'", "en tē anatolē"),
            FactPair("Oldest horoscopes", "Babylon, 410 BCE"),
        ],
        sources: &[
            "Gospel of Matthew 2:1–12; Numbers 24:17; Micah 5:2; Psalm 72; Isaiah 60",
            "Herodotus — Histories 1.101–132",
            "Flavius Josephus — Jewish Antiquities 17",
            "Ptolemy — Tetrabiblos 2.3",
            "Ignatius of Antioch — Letter to the Ephesians 19",
            "Justin Martyr — Dialogue with Trypho 77–78",
            "Origen — Against Celsus 1.58–60",
            "Tertullian — On Idolatry 9",
            "John Chrysostom — Homilies on Matthew 6",
            "Excerpta Latina Barbari",
            "Han shu (History of the Former Han), astronomical treatise",
            "Johannes Kepler — De vero anno quo aeternus Dei filius humanam naturam in utero benedictae Virginis Mariae assumpsit (1614)",
            "A. J. Sachs and C. B. F. Walker — 'Kepler's View of the Star of Bethlehem and the Babylonian Almanac for 7/6 B.C.', Iraq 46 (1984)",
            "Raymond E. Brown — The Birth of the Messiah (1977; rev. 1993)",
            "Francesca Rochberg — Babylonian Horoscopes (1998)",
            "David Pingree — From Astral Omens to Astrology: From Babylon to Bīkāner (1997)",
            "Colin J. Humphreys — 'The Star of Bethlehem — a Comet in 5 BC', Quarterly Journal of the Royal Astronomical Society 32 (1991)",
            "Ernest L. Martin — The Star That Astonished the World (1991)",
            "Michael R. Molnar — The Star of Bethlehem: The Legacy of the Magi (1999)",
            "Mark Kidger — The Star of Bethlehem: An Astronomer's View (1999)",
            "Peter Barthel and George van Kooten, eds. — The Star of Bethlehem and the Magi (2015)",
            "Mark Matney — 'The star that stopped: the Star of Bethlehem and the comet of 5 BCE', Journal of the British Astronomical Association 135 (2025)",
            "Aaron Adair — 'Matthew's Star of Bethlehem is inconsistent with natural objects', npj Heritage Science 14 (2026)",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/man-of-signs",
        category: "traditions",
        title: "The Man of Signs",
        subtitle: "The almanac's Zodiac Man: from head to feet, the body as a calendar for the Moon",
        symbol: "♈",
        astronomy: "The Man of Signs is the figure printed near the front of many American almanacs: a standing man, often with his belly opened, ringed by the twelve signs, with a line from each sign to the part of the body it rules. It is the same image that medieval and Renaissance calendars called the Zodiac Man, and its teaching, melothesia, goes back to Manilius and Ptolemy. The rule that physicians should not cut or bleed a part of the body while the Moon was in its sign came into the almanacs from medieval medicine.\n\nThe order runs from head to foot. Aries rules the head and face, Taurus the neck and throat, Gemini the arms and shoulders, Cancer the breast and stomach, Leo the heart and back, Virgo the bowels, Libra the reins (kidneys) and loins, Scorpio the 'secrets' (the sexual organs), Sagittarius the thighs, Capricorn the knees, Aquarius the legs and ankles, and Pisces the feet. Because the Moon goes through the signs in order, roughly every two and a half days, the sign it is in walks down the body from head to feet once a month and then starts again at the head.",
        astrology: "Mountain people speak of the signs as places in the body: 'the signs are in the head', 'in the heart', 'in the bowels', 'in the knees', 'in the feet'. The figure turns a list of twelve signs into something anyone can remember, and it joins farm work to the body.\n\nThe usual rule is that 'going down' is good for anything that should settle or heal. A calf or a baby was weaned when the signs were passing down through the legs to the feet, so the hurt would pass down and out, and never in the head or the heart. Hogs were butchered with the signs low in the body, often on a waxing Moon, so the meat would not shrink or curl in the pan. Livestock were castrated with the signs below the heart and bowels, and never in the loins, for fear of heavy bleeding; one Foxfire informant told of a hog that bled to death when the Moon changed in the middle of the job.\n\nThe body part ruled by the Moon's sign was held to be tender while the Moon was there. Some held that heart trouble flared in Leo, or that teeth and tonsils came out with less bleeding when the signs were in the knees or feet. A North Carolina collection records that the Moon was thought to govern ailments of the head and of the stomach. A habit was best given up at the new Moon or with the signs in the feet.\n\nThe same body logic appears in African American conjure. A Fayetteville, North Carolina worker interviewed by Harry Middleton Hyatt in the 1930s timed his work by the sign in the part of the body concerned, and waited for the sign to come round again if he missed it.",
        preparation_notes: "Please read this first. The Man of Signs is history and folklore, recorded with respect for the people who used it. It is not medicine. Never use it to time an operation, a dental extraction or any health decision: talk to a qualified health professional. The animal-husbandry rules are recorded as history, not as guidance.",
        keywords: &[
            "Man of Signs",
            "Zodiac Man",
            "melothesia",
            "signs in the feet",
            "signs in the head",
            "almanac",
            "weaning by the signs",
            "Appalachia",
            "body parts",
        ],
        related_slugs: &[
            "kb://traditions/medical-astrology",
            "kb://traditions/planting-by-the-signs",
            "kb://traditions/appalachian-almanac-lore",
            "kb://traditions/granny-women-and-conjure",
            "kb://signs/aries",
            "kb://signs/pisces",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Order", "Aries at the head to Pisces at the feet"),
            FactPair("One walk down the body", "≈ 27.3 days (the Moon's tropical month)"),
            FactPair("'Going down'", "Moon moving from Sagittarius toward Pisces"),
            FactPair("Status", "Folklore and history; not medicine"),
        ],
        sources: &[
            "Manilius — Astronomica, book 2",
            "Eliot Wigginton, ed. — The Foxfire Book (1972), 'Planting by the Signs'",
            "Wayland D. Hand, ed. — The Frank C. Brown Collection of North Carolina Folklore, vol. 6 (1961)",
            "Gerald C. Milnes — Signs, Cures, & Witchery (2007)",
            "Harry Middleton Hyatt — Hoodoo, Conjuration, Witchcraft, Rootwork (1970–78; interviews 1936–40)",
            "A. F. Seward — Planting, Harvesting and Surgical Operations According to the Signs (1920)",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/appalachian-omens",
        category: "traditions",
        title: "Appalachian Omens of the Moon, Stars, Weather and Death",
        subtitle: "Moon rings, shoulder luck, falling stars, war comets, woolly worms and katydids, as folklorists recorded them",
        symbol: "☾",
        astronomy: "Folklore collectors in the early and middle twentieth century wrote down thousands of sky and weather beliefs from Kentucky, North Carolina, Virginia, West Virginia and Tennessee. The largest sets are Daniel and Lucy Thomas's Kentucky Superstitions (1920) and the popular-belief volumes of the Frank C. Brown Collection of North Carolina Folklore (1961, 1964), edited by Wayland Hand. Each item names a county or region, and the same omen often reads one way in one county and the opposite way in the next.\n\nSome of the weather lore watches something real. A ring or halo around the Moon is light bent by ice crystals in high, thin cirrostratus cloud, which often runs ahead of a warm front and its rain by a day or so. Stars twinkle more when the air is turbulent. Winter thunder comes with strong fronts. Other signs, such as the bands on a woolly worm, have no forecasting value that scientists have found. A falling star is a grain of comet dust burning up far overhead.",
        astrology: "The Moon. Counting the stars inside a ring around the Moon told how many days until rain; in some Kentucky versions it told how many rainy days that week, and two rings meant snow within a day. 'Burr around the moon, rain soon' was a North Carolina form. A new crescent tipped onto its back, horns upward, would hold water, so the month would be dry, though some said wet; horns pointing down poured the rain out. The Moon's age at the first snow told how many snows the winter would bring. A red Moon was a sign of war.\n\nThe new Moon over the shoulder. Seeing the first thin crescent clear over the right shoulder brought luck and health for the month, and over the left, bad luck, though one Cumberland County, North Carolina version reversed the rule. Seeing it through trees, brush or window glass was unlucky; through an open window it brought happiness. People turned the money in their pockets, showed the Moon a piece of silver, or wished on it without looking away. Whatever you were doing when you first saw the new Moon, you would do all month. Love divinations asked the new Moon or the first evening star to show a future husband in a dream. Sleeping with moonlight on your face was said to bring wrinkles or muddled wits.\n\nThe stars. A falling star could mean a death in the family, the death of a kinsman living in the direction it fell, a soul going to heaven, a coming wedding, unexpected company, rain, or a lucky wish, depending on the place. Counting stars was risky: counting a hundred brought sickness, and counting your own star could kill you. Counting seven stars for seven nights, or nine for nine, would bring a dream of your future spouse. Old names survived in Southern speech: the 'ellen yard' (ell and yard) for Orion's belt, Job's Coffin for the small diamond of Delphinus, the Seven Stars for the Pleiades, and the Drinking Gourd for the Big Dipper.\n\nComets, aurora and meteor storms. Comets meant war and calamity. People in later years tied the comets of 1811, 1843, 1858 and 1861 to the wars that followed, and the great comet of 1861 was called the War Comet. Before Halley's Comet passed in May 1910, Kentucky papers sold fear along with comet pills. Northern lights were a sign of war: the aurora after the Battle of Fredericksburg in December 1862 was read as victory by one side and doom by the other. On the night of the 1833 Leonid meteor storm, Tennessee families remembered people falling to their knees, certain the Day of Judgment had come.\n\nWeather and death. Rain on Easter brought rain for seven Sundays; the twelve days after Christmas, or the first twelve of January, foretold the twelve months; thunder in winter brought snow within about a week. A woolly worm's black bands, thick corn shucks, heavy nut crops and fogs in August were counted to read the coming winter, and frost was expected three months after the first katydid sang (six weeks in other regions). Dog days, from early July to mid-August, named for Sirius the Dog Star, were thought to make snakes bite and sores heal slowly. Death omens included a bird in the house, a dog howling at night, a picture falling, a clock stopping, an owl calling near a sickroom, a whippoorwill calling from the roof, and a rainbow bending over a house.",
        preparation_notes: "These are recorded beliefs from named collections, kept as history and culture. The death and illness omens are never advice, and nothing here forecasts the weather better than a forecast does. Where counties disagreed, the article keeps both versions.",
        keywords: &[
            "Appalachian omens",
            "folk omens",
            "ring around the Moon",
            "new Moon over shoulder",
            "falling star omen",
            "comet war omen",
            "northern lights omen",
            "woolly worm",
            "katydid frost",
            "dog days",
            "death omens",
            "ellen yard",
            "Job's Coffin",
            "weather lore",
        ],
        related_slugs: &[
            "kb://traditions/appalachian-almanac-lore",
            "kb://traditions/cherokee-sky-lore",
            "kb://stargazing/meteor-showers",
            "kb://stargazing/aurora",
            "kb://comets/comet",
            "kb://comets/halleys-comet",
            "kb://lunations/new-moon",
            "kb://stargazing/moon-for-observers",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Moon halo", "22° ring from ice crystals in cirrostratus"),
            FactPair("Falling star", "Meteor: comet or asteroid dust burning up"),
            FactPair("1833 Leonids", "Meteor storm of 12–13 November 1833"),
            FactPair("Dog days", "Traditionally 3 July – 11 August, after Sirius"),
            FactPair("Status", "Recorded folklore; never advice"),
        ],
        sources: &[
            "Daniel L. Thomas & Lucy B. Thomas — Kentucky Superstitions (1920)",
            "Wayland D. Hand, ed. — The Frank C. Brown Collection of North Carolina Folklore, vols. 6–7 (1961, 1964)",
            "Eliot Wigginton, ed. — The Foxfire Book (1972), weather signs",
            "Patrick W. Gainer — Witches, Ghosts and Signs (1975)",
            "Anthony Cavender — Folk Medicine in Southern Appalachia (2003)",
            "Dictionary of American Regional English — 'ellen yard', 'Job's coffin'",
            "Library of Congress, Chronicling America — Halley's Comet, 1910",
            "Journal of American Folk-Lore — Kentucky and North Carolina mountain folklore (1901, 1907)",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/granny-women-and-conjure",
        category: "traditions",
        title: "Granny Women, Charmers and Conjure",
        subtitle: "Healers, blood stoppers, water witches and rootworkers of the mountains, as history",
        symbol: "🌿",
        astronomy: "In the Appalachian counties of the eighteenth to twentieth centuries, doctors were few and far away. Much of the care fell to local people with a 'gift'. The granny woman was a midwife, herb doctor and adviser who knew the plants, the signs and the words. Others had a single gift: blood stoppers, fire talkers who 'drew out' a burn, wart charmers, thrush doctors, yarb (herb) doctors and water witches. 'Granny witch' is mostly a modern label; the women themselves were usually churchgoing Christians, and the Bible was one of their main tools.\n\nThese practices came from several peoples. The Ulster Scots and English brought charms and second sight; the Pennsylvania Germans brought Braucherei (also called powwow), a Christian healing art of whispered formulas and the sign of the cross, and the charm book Der lange verborgene Freund, printed by John George Hohman in 1820 and in English as The Long Lost Friend in 1846, which mail-order reprints spread through the mountains. Cherokee knowledge of medicinal plants such as ginseng, goldenseal (yellowroot), boneset and bloodroot fed the whole tradition, often without credit. In the same counties, African American conjure, also called hoodoo or rootwork, developed its own history; the two exchanged a good deal over two centuries, and historians keep their stories distinct while recording what they shared.",
        astrology: "Gift rules. A gift was given, never sold. A healer was not thanked or paid in money, or the gift could weaken. Many charms passed only from a man to a woman or a woman to a man, and some were handed on at a deathbed. A child born after its father's death was said to have the power to cure thrush.\n\nWords and timing. Blood stoppers spoke a verse from Ezekiel (16:6); fire talkers blew on a burn and spoke a charm; wart charmers 'bought' a wart for a penny or buried something rubbed on it to rot away. Moon timing runs through these practices. A Pennsylvania German charm for a wen was spoken toward the waxing Moon, and a North Carolina cure told the sufferer to rub a growth while looking at the new Moon, so that one would shrink as the other grew. In conjure the general rule was to draw things in on the waxing Moon and to cut or send away on the waning Moon, with the days of the week also counted: Friday for love, Saturday for banishing, Sunday for success. The Man of Signs body rule appears in conjure too.\n\nWater witching. Dowsers walked a property with a forked stick of witch hazel or willow and watched it dip over water; some also hunted oil or metals, or swung a pendulum over a map. The forked-stick method is recorded among German miners around 1500, and Martin Luther condemned it in 1518.\n\nWitch balls and witchery. Two different things share the name: hollow glass balls hung in windows to catch or turn away evil, and, in Kentucky and Ozark lore, small balls of hair and beeswax said to be thrown by a witch to hurt someone. Collectors such as Patrick Gainer and Ruth Ann Musick sorted mountain beliefs into white witchery (healing, divination, protection), black witchery (harm), and the witch doctor's counter-work.",
        preparation_notes: "Please read this first. This article is history, written with respect for the families and communities, white, Black and Cherokee, who kept these practices. Nothing in it is medical advice, and folk cures must never replace a doctor. Hoodoo and rootwork are living traditions with their own teachers; the best sources are the practitioners and the scholars they recommend.",
        keywords: &[
            "granny women",
            "granny witch",
            "charmers",
            "blood stopping",
            "fire talking",
            "water witching",
            "dowsing",
            "Braucherei",
            "powwow",
            "Long Lost Friend",
            "hoodoo",
            "rootwork",
            "conjure",
            "witch balls",
        ],
        related_slugs: &[
            "kb://traditions/appalachian-almanac-lore",
            "kb://traditions/man-of-signs",
            "kb://traditions/appalachian-omens",
            "kb://traditions/cherokee-sky-lore",
            "kb://traditions/medical-astrology",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Hohman's charm book", "1820 (German); 1846 (English)"),
            FactPair("Conjure timing", "Waxing Moon draws in; waning Moon sends away"),
            FactPair("Hyatt interviews", "1936–40, published 1970–78 in five volumes"),
            FactPair("Status", "History and culture; never medical advice"),
        ],
        sources: &[
            "Gerald C. Milnes — Signs, Cures, & Witchery: German Appalachian Folklore (2007)",
            "John George Hohman — Der lange verborgene Freund (1820); The Long Lost Friend, ed. Daniel Harms (2012)",
            "Harry Middleton Hyatt — Hoodoo, Conjuration, Witchcraft, Rootwork (1970–78)",
            "Catherine Yronwode — Hoodoo Herb and Root Magic (2002)",
            "Patrick W. Gainer — Witches, Ghosts and Signs (1975)",
            "Ruth Ann Musick — The Telltale Lilac Bush (1965)",
            "Wayland D. Hand, ed. — The Frank C. Brown Collection of North Carolina Folklore, vol. 6 (1961)",
            "Anthony Cavender — Folk Medicine in Southern Appalachia (2003)",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/cherokee-sky-lore",
        category: "traditions",
        title: "Cherokee Sky Lore",
        subtitle: "Where the Dog Ran, the Seven Boys, the eclipse frog and the thirteen moons, as Cherokee storytellers told them",
        symbol: "✧",
        astronomy: "The Cherokee homeland lies in the southern Appalachians, and Cherokee people, including the Eastern Band of Cherokee Indians in North Carolina, live there still. Most of what is in print about Cherokee sky knowledge comes from two outsiders who listened to Cherokee storytellers around the turn of the twentieth century: James Mooney, whose Myths of the Cherokee was published by the Bureau of American Ethnology in 1900, and Stansbury Hagar, who wrote down star lore in North Carolina in 1898 and published Cherokee Star-Lore in 1906. Their accounts belong to the Cherokee who told them, not to Appalachian folklore in general, and Cherokee knowledge keepers today are the authority on them.\n\nHagar found that the morning and evening stars were not told apart as separate bodies, that the Big Dipper and the Pleiades were the most important star groups, and that few star names were still in use in his day.",
        astrology: "Where the Dog Ran. The Milky Way is Gi'li-utsun'stanun'yi, 'where the dog ran'. A dog stole cornmeal and ran off to the north, the meal spilling from its mouth across the sky as a white trail. In Hagar's version the meal belonged to a woman grinding corn, and the trail turned with the seasons.\n\nThe Boys. The Pleiades are Ani'tsutsa, 'the Boys'. Seven boys who kept on dancing around the townhouse were lifted up into the sky. Six of them are the Pleiades; the seventh, pulled back by his mother, sank into the earth, where a pine tree grew over him, a tree of the same nature as the stars. Hagar was told that the position of the Pleiades marked the year and its seasons, including planting time and the fall of the leaves.\n\nSun, Moon and eclipses. In Cherokee story the Sun is a woman and the Moon her brother; the spots on the Moon are ashes she rubbed on the face of a secret visitor so she would know him by day. In an eclipse, a huge frog up in the sky was trying to gulp down the Sun or the Moon, and people made noise to frighten it off. Comets were called fire panthers, and the great meteor storm of 1833 was later remembered as a warning of the forced Removal of 1838.\n\nThe moons. A traditional Cherokee year is often described as thirteen moons, each with its own name and ceremonies, among them a planting moon and the Green Corn season. A teaching sometimes linked to it counts thirteen plates in the centre of a turtle's shell for the moons and twenty-eight around its edge for the days of a moon.",
        preparation_notes: "These stories belong to the Cherokee people. They are retold here briefly from published ethnography, with gratitude, and are not presented as generic Appalachian lore. For the living tradition, look to the Cherokee Nation, the Eastern Band of Cherokee Indians and the United Keetoowah Band.",
        keywords: &[
            "Cherokee",
            "Cherokee star lore",
            "Milky Way",
            "Where the Dog Ran",
            "Pleiades",
            "Ani'tsutsa",
            "eclipse frog",
            "thirteen moons",
            "Mooney",
            "Hagar",
        ],
        related_slugs: &[
            "kb://traditions/appalachian-almanac-lore",
            "kb://traditions/appalachian-omens",
            "kb://stargazing/milky-way-core",
            "kb://stargazing/eclipses",
            "kb://stargazing/meteor-showers",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Milky Way", "Gi'li-utsun'stanun'yi, 'where the dog ran'"),
            FactPair("Pleiades", "Ani'tsutsa, 'the Boys'"),
            FactPair("Eclipse", "A sky frog swallowing the Sun or Moon"),
            FactPair("Main sources", "Mooney (1900), Hagar (1906)"),
        ],
        sources: &[
            "James Mooney — Myths of the Cherokee (Bureau of American Ethnology, 1900)",
            "Stansbury Hagar — 'Cherokee Star-Lore', in Boas Anniversary Volume (1906)",
            "Cherokee Nation and Eastern Band of Cherokee Indians — public cultural materials",
        ],
    },
    ArticleDef {
        slug: "kb://traditions/how-we-use-natal-astrology",
        category: "traditions",
        title: "How Do We Use Natal Astrology?",
        subtitle: "Fate, freedom, prediction and self-knowledge: the main schools of thought, side by side",
        symbol: "☉",
        astronomy: "A birth chart is a map of the sky for one moment and place: where the Sun, Moon and planets stood along the zodiac, and which part of the sky was rising, culminating and setting. That much is astronomy, and everyone who reads charts agrees on it. What the map means, and what you should do with it, is where astrologers have always disagreed.\n\nThis article gathers those views. It draws on published astrology books, from classical and medieval texts to modern ones, and on what today's practising community says and teaches. Views are grouped by approach, not by person, and every school is given a fair hearing; none is presented as the right one. Many working astrologers mix several of these approaches.",
        astrology: "Signs or causes? The oldest question is whether the planets make things happen or only show them. One ancient view held that the stars are signs, like letters in which events can be read, without causing them. Another, which came to dominate from late antiquity onward, explained astrology as a physical influence of the heavens, alongside the seasons and the tides. Modern astrologers often return to the first view, describing the chart as a mirror or a symbol that corresponds with a life rather than pushing it, sometimes in the language of synchronicity. Others still speak of planetary energies or influences. The question matters in practice: if planets cause events, a reading forecasts; if they are signs, a reading interprets.\n\nFate and free will. Some ancient writers held that fate is fixed and the astrologer's job is to see it clearly; others in the Roman era held that destiny decides everything and yet people remain answerable for their deeds. Later Christian and Islamic authorities accepted natural influences on the body and the weather but condemned any claim that the stars compel the will. Indian tradition frames the question through karma: some schools distinguish fixed karma, which is very hard to change, from karma that effort and remedies can change, so that fate and freedom are both part of one account. Many modern astrologers say the chart shows tendencies and potentials, not certainties, and that what a person does with them counts more than any configuration. Others reply that this underrates how much of life really is given.\n\nDescription or prediction? Traditional and predictive astrologers, Hellenistic, medieval, Renaissance and Vedic alike, use a chart to make concrete judgements: about temperament, health, wealth, marriage, children and career, and about when things will happen, through time-lord systems, directions, profections, returns, transits and dashas. Psychological astrologers, influenced by depth psychology, read the chart mainly as a portrait of character, of inner needs and conflicts, and use timing to describe phases of inner development rather than outer events. Humanistic astrologers treat the whole chart as a single pattern, a seed of potential, and see the reading as help toward realising it. Some predictive practitioners answer that a portrait without timing leaves out much of what clients actually ask about; some psychological practitioners answer that confident event predictions can do harm. Many astrologers now do both.\n\nThe soul and its purpose. Evolutionary and karmic approaches read the chart as a record of a soul's past and its intended growth, often through the lunar nodes and Pluto, and see a life's difficulties as lessons chosen or inherited. Esoteric schools place the chart within a larger spiritual development. Others, including many traditionalists, regard these as beliefs added to astrology rather than found in its classical sources. Vedic astrology has long held karma at its centre, but in its own terms: the birth chart shows what the person brings into this life, and electional astrology chooses good times to act.\n\nThe ethics of a reading. Across schools, writers warn that a prediction can shape the life it predicts: a fearful client may bring about, or suffer from, what they were told. Common advice includes speaking about hard placements with care, suiting the style of a reading to the person, avoiding jargon, never claiming certainty about death or disaster, not reading for people who have not asked, and sending clients to doctors, lawyers or therapists for what astrology cannot do. Horary-minded traditionalists add that the astrologer's own state belongs to the judgement, and that a confused question gives a confused chart.\n\nWhat is a consultation for? Answers range from a practical forecast to help with a decision, to a conversation that helps someone understand their own patterns, to a spiritual practice. Many practitioners say that the best outcome is that a client leaves knowing themselves better and feeling more able to choose. Others say that people come wanting to know what will happen, and an astrologer should be willing to say.\n\nPARABOLA's stance. PARABOLA computes the sky precisely and shows the techniques of each tradition in its own terms. It does not decide between these philosophies, and it leaves to you how, and whether, to use them.",
        preparation_notes: "These perspectives are gathered from published books and from today's practising community, paraphrased and grouped by approach. No view is attributed to any individual. Astrology is a body of practice and belief, not established science, and nothing here replaces professional medical, legal, financial or psychological advice.",
        keywords: &[
            "natal astrology",
            "birth chart",
            "philosophy of astrology",
            "fate and free will",
            "signs or causes",
            "predictive astrology",
            "psychological astrology",
            "humanistic astrology",
            "evolutionary astrology",
            "karmic astrology",
            "ethics of astrology",
            "astrological consultation",
        ],
        related_slugs: &[
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://traditions/master-of-the-nativity",
            "kb://traditions/zodiacal-releasing",
            "kb://traditions/vimshottari-dasha",
            "kb://traditions/annual-profections",
            "kb://transits/saturn-return",
            "kb://traditions/barbault-cyclic-index",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("What a chart is", "The sky for one moment and place"),
            FactPair("Main questions", "Signs or causes; fate or freedom; describe or predict"),
            FactPair("Sources", "Published books and the practising community"),
            FactPair("Status", "Perspectives, not settled fact"),
        ],
        sources: &[
            "Published astrology books, classical to modern",
            "Contemporary practitioners",
        ],
    },
    // ── STARGAZING ───────────────────────────────────────────────────────────
    ArticleDef {
        slug: "kb://stargazing/overview",
        category: "stargazing",
        title: "Stargazing: A Guide to the Night Sky",
        subtitle: "What you can see, when to look, and how to give your eyes the best chance",
        symbol: "🔭",
        astronomy: "You do not need a telescope to enjoy the sky. On a clear, moonless night away from city lights, the unaided eye can see a few thousand stars, five planets, the Milky Way, meteors, satellites, and the Andromeda Galaxy, about 2.5 million light-years away. A pair of binoculars shows the moons of Jupiter, the craters of the Moon and many star clusters.\n\nThree things decide what you will see: how dark the sky is, how much of the Moon is up, and how long your eyes have had to adjust. The sky is only fully dark once the Sun is more than 18° below the horizon. A bright Moon washes out faint objects the way city lights do. And the eye takes 20 to 30 minutes in the dark to reach most of its night sensitivity, which one glance at a white screen can undo.\n\nThe sky also turns. Because Earth spins, the stars rise in the east and set in the west, and because Earth goes around the Sun, each star rises about four minutes earlier every night. That is why the constellations change with the seasons: Orion fills winter evenings in the Northern Hemisphere and Scorpius the summer ones. The planets wander along the ecliptic, the Sun's yearly path, and the Moon follows close to it too.\n\nBrightness is measured in magnitudes, where smaller numbers are brighter: Sirius is about −1.5, Venus can reach about −4.5, the faintest stars a dark sky allows are around magnitude 6 to 7, and each step of one magnitude is about 2.5 times in brightness. For sizes and distances on the sky, your hand at arm's length is a ruler: a little finger covers about 1°, a fist about 10°.",
        astrology: "For most of history, astronomy and astrology were one practice of watching the sky. The Babylonian diaries, the Chinese court records and the medieval almanacs were written by people who stood outside and looked. Astrologers still talk about things anyone can see, such as a planet rising before the Sun, a planet turning retrograde, or a crescent Moon after the new Moon. This section stays with the sky as it is, and links to the traditions where they read meaning into it.",
        preparation_notes: "Before you go out: check the cloud forecast, the Moon's phase and rising time, and what is up tonight. Bring a red light, warm clothes and something to lie or sit on. Give your eyes half an hour, and look a little to one side of faint things, where the eye is more sensitive.",
        keywords: &[
            "stargazing",
            "night sky",
            "astronomy for beginners",
            "naked eye",
            "binoculars",
            "magnitude",
            "constellations",
            "dark adaptation",
        ],
        related_slugs: &[
            "kb://stargazing/beginners-checklist",
            "kb://stargazing/twilight-and-darkness",
            "kb://stargazing/moon-for-observers",
            "kb://stargazing/dark-skies-and-light-pollution",
            "kb://stargazing/milky-way-core",
            "kb://stargazing/naked-eye-planets",
            "kb://stargazing/planet-parades",
            "kb://stargazing/meteor-showers",
            "kb://stargazing/eclipses",
            "kb://stargazing/aurora",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Full darkness", "Sun more than 18° below the horizon"),
            FactPair("Dark adaptation", "20–30 minutes for most of it"),
            FactPair("Stars rise earlier", "≈ 4 minutes each night"),
            FactPair("Hand at arm's length", "Little finger ≈ 1°, fist ≈ 10°"),
            FactPair("Magnitude step", "1 magnitude ≈ 2.5× brightness"),
        ],
        sources: &[
            "NASA Science — Night Sky Network and What's Up monthly guides",
            "IAU — The Constellations",
            "Sky & Telescope — Getting Started in Astronomy",
            "U.S. Naval Observatory — Astronomical Applications",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/twilight-and-darkness",
        category: "stargazing",
        title: "Sunrise, Sunset, Twilight and True Darkness",
        subtitle: "Civil, nautical and astronomical twilight, and why some summer nights never get fully dark",
        symbol: "🌅",
        astronomy: "Sunrise and sunset are the moments the Sun's upper edge touches a level horizon. The air bends sunlight, lifting the Sun's image by about half a degree near the horizon, roughly the Sun's own width, so we see the whole Sun for a couple of minutes after it has geometrically set. Almanacs therefore compute sunrise and sunset for the Sun's centre about 0.83° below the horizon. For the same reason, day and night are not exactly twelve hours each at the equinoxes: the day is a few minutes longer.\n\nTwilight is the glow after sunset and before sunrise, when sunlight still reaches the upper air. It is divided by how far the Sun is below the horizon. Civil twilight runs from sunset until the Sun is 6° down: there is still light to read by, and the brightest planets and stars appear. Nautical twilight runs from 6° to 12°: the horizon fades from view at sea, and most named stars come out. Astronomical twilight runs from 12° to 18°: the sky looks dark to most people, but a faint glow still hides the dimmest objects. When the Sun is more than 18° down, it is astronomical night, and only then is the sky as dark as it will get. The same steps happen in reverse before dawn.\n\nHow long this takes depends on latitude and season, because it depends on how steeply the Sun sinks. Near the equator the Sun drops almost straight down, and full darkness comes a little over an hour after sunset. At mid-latitudes it takes about an hour and a half to two hours, longest in summer. Around the June solstice, places north of about 48.5° N never reach astronomical night, places north of about 54.5° N never get past nautical twilight, and north of about 60.5° N civil twilight lasts all night: these are the white nights. The same happens in the far south around the December solstice.\n\nPhotographers speak of the golden hour, when the Sun is low and the light warm, and the blue hour, the deep blue of civil and nautical twilight. They are informal names, not fixed definitions.",
        astrology: "Astrologers mark the same moments for different reasons. The Sun's rising and setting divide a day chart from a night chart, the basis of sect in Hellenistic astrology. The unequal planetary hours of the old electional tradition divide daylight and night each into twelve parts, so their length changes with the season. And the first and last appearances of planets and stars in twilight, their heliacal risings and settings, were watched in Babylon and Egypt as signs of the season and as omens.",
        preparation_notes: "For stargazing, plan for astronomical night, not sunset. In northern summers above about 48° latitude, the darkest sky you will get is late astronomical twilight around local midnight. For photographs of the Milky Way, wait until the Sun is at least 18° down and the Moon has set.",
        keywords: &[
            "sunrise",
            "sunset",
            "twilight",
            "civil twilight",
            "nautical twilight",
            "astronomical twilight",
            "astronomical night",
            "white nights",
            "golden hour",
            "blue hour",
            "refraction",
        ],
        related_slugs: &[
            "kb://stargazing/overview",
            "kb://stargazing/milky-way-core",
            "kb://stargazing/beginners-checklist",
            "kb://traditions/sect-hairesis",
            "kb://astronomy/equinoxes-solstices-precession",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Sunrise/sunset", "Sun's centre ≈ 0.83° below the horizon"),
            FactPair("Civil twilight", "Sun 0°–6° below the horizon"),
            FactPair("Nautical twilight", "Sun 6°–12° below"),
            FactPair("Astronomical twilight", "Sun 12°–18° below"),
            FactPair("No astronomical night at June solstice", "North of ≈ 48.5° N"),
        ],
        sources: &[
            "U.S. Naval Observatory — Rise, Set, and Twilight Definitions",
            "Explanatory Supplement to the Astronomical Almanac (3rd ed., 2013)",
            "Jean Meeus — Astronomical Algorithms (2nd ed., 1998)",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/milky-way-core",
        category: "stargazing",
        title: "Seeing the Milky Way and Its Core",
        subtitle: "When and where the bright heart of our galaxy is up, and the dark sky it needs",
        symbol: "🌌",
        astronomy: "The Milky Way is our own galaxy, a flat disk of a few hundred billion stars, seen edge-on from inside. Its band of light circles the whole sky. The brightest, widest part lies toward the galactic centre, about 26,000 light-years away in the direction of Sagittarius, next to Scorpius. Dark lanes of dust, the Great Rift, split the band from Cygnus down to Sagittarius.\n\nWhen. The Sun passes in front of the galactic centre around 18–19 December each year, so from about November to January the core is lost in daylight. It is opposite the Sun, and so highest around local midnight, in mid-June. From mid-northern latitudes the core first shows low in the south-east before dawn in February and March, is up for much of the night from about May to August, and by October it is only briefly visible low in the south-west after dusk. People call this the Milky Way season.\n\nWhere. The galactic centre lies about 29° south of the celestial equator, so how high it climbs depends on your latitude: its greatest altitude is 90° minus the distance in degrees between your latitude and 29° S. From 30° S it passes almost overhead, and the southern sky shows the core at its best. From 40° N it never gets above about 21°, and from 50° N about 11°. North of about 61° N it never rises at all. The rest of the band, through Cygnus, Cassiopeia and Perseus, is visible from the north much of the year, and the fainter winter Milky Way runs past Orion.\n\nWhat it needs. The Milky Way is faint and spread out, so it needs a dark sky: around Bortle class 4 or darker to show structure, no Moon above the horizon, the Sun more than 18° below the horizon, and eyes adapted to the dark. In a city it is invisible.",
        astrology: "The galactic centre sits at about 27° Sagittarius in the tropical zodiac, and some modern astrologers read planets near that degree as linked to something larger than the self. Traditional astrology did not use it, since the galactic centre was only located in the twentieth century. Folk traditions named the band after what they knew: a road of straw or milk, a river, the path souls travel. In Cherokee story it is the trail of cornmeal a dog spilled as it ran; in a North Carolina saying, the way the 'milkmaid's path' points at night shows the next day's wind.",
        preparation_notes: "Check three things for a given night: that the core is above the horizon during astronomical night, that the Moon is down, and that the sky is dark where you will stand. The week around the new Moon between May and August is the classic window in the Northern Hemisphere.",
        keywords: &[
            "Milky Way",
            "Milky Way core",
            "galactic centre",
            "Milky Way season",
            "Sagittarius",
            "Great Rift",
            "dark sky",
            "astrophotography",
        ],
        related_slugs: &[
            "kb://astronomy/galactic-center",
            "kb://stargazing/dark-skies-and-light-pollution",
            "kb://stargazing/twilight-and-darkness",
            "kb://stargazing/moon-for-observers",
            "kb://traditions/cherokee-sky-lore",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Galactic centre", "RA 17h 45.6m, Dec −29.0° (Sagittarius)"),
            FactPair("Distance", "≈ 26,000 light-years"),
            FactPair("Highest at midnight", "Mid-June"),
            FactPair("Behind the Sun", "Around 18–19 December"),
            FactPair("Highest altitude", "90° − |latitude + 29°|; never rises north of ≈ 61° N"),
        ],
        sources: &[
            "NASA Science — The Milky Way Galaxy",
            "GRAVITY Collaboration — distance to Sagittarius A* (Astronomy & Astrophysics, 2019)",
            "IAU — Galactic coordinate system",
            "John E. Bortle — 'Introducing the Bortle Dark-Sky Scale', Sky & Telescope (2001)",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/planet-parades",
        category: "stargazing",
        title: "Planet Parades and Alignments",
        subtitle: "What a 'planet parade' really is, what you can see of it, and what it does not do",
        symbol: "🪐",
        astronomy: "'Planet parade' is not a term astronomers use. It is a popular name for times when several planets are above the horizon together, often strung along one part of the sky after dusk or before dawn. Because all the planets orbit close to the same plane, they always appear near the ecliptic, the Sun's path across the sky, so when several are up at once they seem to stand in a line or a gentle arc.\n\nThey are not lined up in space. Seen from above the Solar System, the planets in a 'parade' sit at very different angles around the Sun and at very different distances from us; they only lie in roughly the same direction from Earth. A parade can stretch across more than half the sky, and often one or two of the planets are too close to the Sun to see in the twilight.\n\nOnly five planets are easy to see without help: Mercury, Venus, Mars, Jupiter and Saturn. Uranus is at the very edge of naked-eye visibility under an excellent sky, and Neptune always needs binoculars or a telescope. So headlines about six or seven planets in a parade mean you will see three or four of them with your eyes. A close pairing of two planets, called a conjunction, is often the more striking sight.\n\nAlignments do not affect Earth in any way anyone has measured. The tidal pull of the planets is tiny: even Venus at its closest pulls on Earth's oceans less than a ten-thousandth as much as the Moon does, and lining several planets up does not add up to anything noticeable. Claims that a parade will cause earthquakes or other disasters have no basis.",
        astrology: "Astrologers care where the planets are along the zodiac, and a parade usually means several planets gathered into a few neighbouring signs, which in a chart is called a stellium. Chinese court astronomers recorded gatherings of the five visible planets as omens of a change of dynasty. In mundane astrology, André Barbault's cyclic index measures how tightly the slow planets are bunched together, and reads close clusters as times of collective strain. These are readings astrologers give; they are not physical effects.",
        preparation_notes: "To see a parade, look up which planets are above the horizon an hour after sunset or an hour before sunrise, and find a spot with a clear view low along that horizon. Mercury and Venus stay close to the Sun, so they are low in twilight. Binoculars help with Mercury, Uranus and the moons of Jupiter.",
        keywords: &[
            "planet parade",
            "planetary alignment",
            "planet alignment",
            "conjunction",
            "ecliptic",
            "stellium",
            "visible planets",
        ],
        related_slugs: &[
            "kb://stargazing/naked-eye-planets",
            "kb://aspects/conjunction",
            "kb://traditions/barbault-cyclic-index",
            "kb://astronomy/retrograde-and-synodic-cycles",
            "kb://stargazing/overview",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Official term?", "No; popular name for several planets in view"),
            FactPair("Naked-eye planets", "Mercury, Venus, Mars, Jupiter, Saturn"),
            FactPair("Needs optics", "Neptune always; Uranus almost always"),
            FactPair("Tidal pull of Venus", "Under 1/10,000 of the Moon's"),
            FactPair("Effect on Earth", "None measurable"),
        ],
        sources: &[
            "NASA Science — Planetary alignments and 'planet parades', What's Up guides",
            "Royal Museums Greenwich — What is a planetary alignment?",
            "Jean Meeus — Mathematical Astronomy Morsels (1997), planetary groupings",
            "André Barbault — Les astres et l'histoire (1967)",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/meteor-showers",
        category: "stargazing",
        title: "Meteor Showers",
        subtitle: "Shooting stars, radiants and ZHR, and the major showers through the year",
        symbol: "☄",
        astronomy: "A meteor, or shooting star, is a streak of light made by a speck of rock or dust, usually smaller than a grain of sand, hitting Earth's atmosphere at tens of kilometres per second and burning up roughly 80 to 120 km overhead. A few appear on any dark night. A meteor shower happens when Earth passes through a stream of debris left along the orbit of a comet, or occasionally an asteroid, on the same dates each year.\n\nThe meteors of a shower seem to fly out from one point in the sky, the radiant, which gives the shower its name: the Perseids from Perseus, the Geminids from Gemini. This is perspective, like snowflakes rushing at a car's headlights. You do not need to look at the radiant; meteors appear all over the sky, and those far from the radiant have longer trails.\n\nThe strength of a shower is given as its ZHR, zenithal hourly rate: the number one observer would see in an hour under a perfectly dark sky, with stars down to magnitude 6.5 visible and the radiant straight overhead. Real counts are almost always lower, often by half or more, because of moonlight, light pollution and a lower radiant. Rates are usually best after midnight, when your side of Earth faces forward along its orbit, and when the radiant is high.\n\nThe major showers, with typical peak dates and ZHRs (they vary from year to year): the Quadrantids, 3–4 January, about 80–120 for only a few hours; the Lyrids, 22–23 April, about 18, from comet Thatcher; the Eta Aquariids, 5–6 May, about 50, best from the Southern Hemisphere, from Halley's Comet; the Perseids, 12–13 August, about 100, from comet Swift–Tuttle; the Orionids, 21–22 October, about 20, also from Halley; the Leonids, 17–18 November, about 15, from comet Tempel–Tuttle; the Geminids, 13–14 December, about 120–150, from the asteroid 3200 Phaethon; and the Ursids, 21–22 December, about 10.\n\nOnce in a while Earth hits a dense clump of debris and a shower becomes a storm. The Leonid storm of 12–13 November 1833 over North America was so intense that it helped found the scientific study of meteors, and in 1966 observers in the western United States saw dozens of Leonids a second for a short time.",
        astrology: "Shooting stars have been read as omens and wishes in nearly every culture. Medieval Europeans called the August Perseids the tears of Saint Lawrence, whose feast falls on 10 August. In the American South a falling star meant a death, a wedding, a soul going to heaven or a wish granted, depending on the county, and many shooting stars at once meant war. The 1833 Leonid storm was remembered across the South as the night the stars fell, and many who saw it thought it was the Day of Judgment.",
        preparation_notes: "Pick a peak night when the Moon is down or a thin crescent. Go somewhere dark, lie back on a reclining chair or blanket, and take in as much sky as you can. Let your eyes adapt for at least 20 minutes and keep your phone dimmed. Patience pays: meteors come in clusters and lulls.",
        keywords: &[
            "meteor shower",
            "shooting stars",
            "meteors",
            "radiant",
            "ZHR",
            "Perseids",
            "Geminids",
            "Quadrantids",
            "Leonids",
            "Orionids",
            "Lyrids",
            "Eta Aquariids",
            "fireball",
        ],
        related_slugs: &[
            "kb://comets/comet-swift-tuttle",
            "kb://comets/halleys-comet",
            "kb://comets/comet",
            "kb://stargazing/moon-for-observers",
            "kb://stargazing/dark-skies-and-light-pollution",
            "kb://traditions/appalachian-omens",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Burn-up height", "≈ 80–120 km"),
            FactPair("ZHR", "Rate per hour under ideal sky, radiant overhead"),
            FactPair("Perseids", "Peak ≈ 12–13 Aug, ZHR ≈ 100"),
            FactPair("Geminids", "Peak ≈ 13–14 Dec, ZHR ≈ 120–150"),
            FactPair("Best time", "After midnight, Moon down"),
        ],
        sources: &[
            "International Meteor Organization — Meteor Shower Calendar",
            "NASA Science — Meteors and Meteorites",
            "American Meteor Society — Meteor Showers",
            "Peter Jenniskens — Meteor Showers and their Parent Comets (2006)",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/moon-for-observers",
        category: "stargazing",
        title: "The Moon for Observers",
        subtitle: "Phases, rising times, the best nights to look at the Moon and the best nights to avoid it",
        symbol: "🌓",
        astronomy: "The Moon goes from new to full and back in about 29.5 days. Its phases are simply how much of its sunlit half we see. At new Moon it lies roughly between Earth and the Sun and is lost in the glare. A thin crescent appears low in the west after sunset a day or two later. First quarter, half lit, stands high in the south (in the north of the world) at sunset and sets around midnight. Full Moon rises near sunset and is up all night. Last quarter rises around midnight and is high at dawn. On average the Moon rises about 50 minutes later each day, though this varies a lot with the season.\n\nFor looking at the Moon itself, full Moon is the worst time: the Sun shines straight down on it and there are no shadows. The best views come along the terminator, the line between day and night, where low sunlight throws crater walls and mountains into relief; the days around first and last quarter are ideal. Ordinary binoculars show the dark plains called maria, the largest craters and, near full Moon, the bright rays from the crater Tycho. On a young crescent you can often see the dark part glow faintly: that is earthshine, sunlight reflected off Earth.\n\nFor everything else, the Moon is the greatest source of natural light pollution. A full or gibbous Moon hides the Milky Way, faint meteors and dim galaxies. The darkest stretch of the month is the week or so around new Moon. In the evenings, the sky stays Moon-free from about last quarter until a few days after new Moon; in the hours before dawn, from a few days before new Moon until about first quarter.\n\nSome named Moons: the Harvest Moon is the full Moon nearest the September equinox, which at northern mid-latitudes rises only a little later from night to night, giving bright evenings at harvest; a so-called supermoon is a full Moon near perigee, which looks about 14% wider and about 30% brighter than one near apogee, hard to tell by eye; and the Moon looks larger near the horizon only as an illusion of perception.",
        astrology: "The Moon is the fastest body astrologers use. It changes sign about every two and a half days, which is why Appalachian almanacs could time planting, weaning and butchering by 'the signs'. The phase cycle from new to full is read in astrology as growth and the waning half as release, and the old names of the full Moons in American almanacs (Wolf, Harvest, Hunter's) were adopted from earlier settlers and Indigenous calendars. In folk belief across the mountains, the first sight of the new crescent over your right shoulder brought luck for the month.",
        preparation_notes: "Planning a dark-sky night? Look up the Moon's phase and its rising and setting times for your location, not just the phase. A first-quarter Moon sets around midnight, leaving the rest of the night dark; a last-quarter Moon leaves the evening dark.",
        keywords: &[
            "Moon phases",
            "new Moon",
            "full Moon",
            "first quarter",
            "last quarter",
            "terminator",
            "earthshine",
            "Harvest Moon",
            "supermoon",
            "moonrise",
            "dark sky",
        ],
        related_slugs: &[
            "kb://lunations/new-moon",
            "kb://lunations/first-quarter",
            "kb://lunations/full-moon",
            "kb://lunations/last-quarter",
            "kb://bodies/moon",
            "kb://astronomy/perigee-apogee-apsides",
            "kb://traditions/planting-by-the-signs",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Synodic month", "≈ 29.53 days"),
            FactPair("Rises later each day", "≈ 50 minutes on average"),
            FactPair("Best detail", "Near first and last quarter, along the terminator"),
            FactPair("Darkest nights", "The week around new Moon"),
            FactPair("Perigee vs apogee full Moon", "≈ 14% wider, ≈ 30% brighter"),
        ],
        sources: &[
            "NASA Science — Moon Phases",
            "U.S. Naval Observatory — Phases of the Moon",
            "Ernest H. Cherrington Jr. — Exploring the Moon Through Binoculars and Small Telescopes (1984)",
            "Jean Meeus — Astronomical Algorithms (2nd ed., 1998)",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/dark-skies-and-light-pollution",
        category: "stargazing",
        title: "Dark Skies and Light Pollution",
        subtitle: "The Bortle scale, skyglow, and how to find and protect a dark sky",
        symbol: "🌃",
        astronomy: "Light pollution is artificial light where it is not needed. Its most visible form is skyglow, the bright dome over towns made by light scattered back down from the air. It also includes glare, which dazzles the eye, and light trespass, light spilling onto places it was never meant for. Skyglow from a city can be seen as a glow on the horizon from many tens of kilometres away.\n\nThe Bortle scale, published by John E. Bortle in Sky & Telescope in 2001, rates a sky from class 1 to class 9 by what you can see. Class 1, an excellent dark site, shows stars to about magnitude 7.6–8.0, the Milky Way casting faint shadows, and the zodiacal light. Class 3, a rural sky, still shows a richly structured Milky Way, with some glow on the horizon. Class 4, the rural-suburban transition, shows the Milky Way well only high overhead. In a class 5 suburban sky it is weak and washed out, in class 6 or 7 barely visible or gone, and in an inner-city class 9 sky only the Moon, the planets and the brightest stars show, the faintest stars being about magnitude 4.\n\nThe scale is judged by eye. A sky-quality meter measures it as brightness per square arcsecond in magnitudes, where higher numbers are darker; about 22 is an excellent dark site. The New World Atlas of Artificial Night Sky Brightness (Falchi and colleagues, 2016) found that more than 80% of the world's people live under light-polluted skies and that the Milky Way is hidden from more than a third of humanity, including about 60% of Europeans and nearly 80% of North Americans.\n\nLight pollution can be reversed the moment a light is switched off or shielded. Fully shielded fixtures that point down, warm colour temperatures, lights only where and when they are needed, and dimming late at night all help, and they save energy. DarkSky International certifies dark-sky parks, reserves and communities around the world.",
        astrology: "For almost all of history every sky was a class 1 sky. The astronomers of Babylon, Alexandria and the medieval observatories, and the farmers who read the Moon and stars for planting and weather, saw the Milky Way and the faint stars of the zodiac every clear night. Much of the sky lore in this knowledgebase was made under skies most people today have never seen.",
        preparation_notes: "Use a light-pollution map to find darker sky within reach; even an hour's drive can move you two or three Bortle classes. Get the city glow behind you, avoid nights with a bright Moon, and let your eyes adapt.",
        keywords: &[
            "light pollution",
            "dark sky",
            "Bortle scale",
            "skyglow",
            "sky quality meter",
            "SQM",
            "dark sky park",
            "DarkSky International",
            "limiting magnitude",
        ],
        related_slugs: &[
            "kb://stargazing/milky-way-core",
            "kb://stargazing/beginners-checklist",
            "kb://stargazing/moon-for-observers",
            "kb://stargazing/meteor-showers",
            "kb://stargazing/overview",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Bortle class 1", "Stars to ≈ magnitude 7.6–8.0"),
            FactPair("Bortle class 9", "Stars to ≈ magnitude 4"),
            FactPair("Excellent sky (SQM)", "≈ 22 magnitudes per square arcsecond"),
            FactPair("People under light-polluted skies", "More than 80% (Falchi et al., 2016)"),
            FactPair("Milky Way hidden from", "More than a third of humanity"),
        ],
        sources: &[
            "John E. Bortle — 'Introducing the Bortle Dark-Sky Scale', Sky & Telescope (February 2001)",
            "Fabio Falchi et al. — 'The new world atlas of artificial night sky brightness', Science Advances (2016)",
            "DarkSky International — Lighting principles and dark-sky places",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/naked-eye-planets",
        category: "stargazing",
        title: "Seeing the Planets with the Naked Eye",
        subtitle: "Mercury, Venus, Mars, Jupiter and Saturn: how to recognise them and when each is best",
        symbol: "♃",
        astronomy: "Five planets are easy to see without optics, and people have watched them since prehistory: Mercury, Venus, Mars, Jupiter and Saturn. They look like bright stars, but they move against the stars from week to week, they keep to the band of the zodiac, and they usually shine with a steadier light, because a planet shows a tiny disk rather than a point and so twinkles less.\n\nMercury and Venus orbit inside Earth's orbit, so they never stray far from the Sun and show up only in the evening after sunset or in the morning before sunrise. Mercury gets at most about 18° to 28° from the Sun, so it is always low in twilight and easy to miss; from mid-northern latitudes its best evening showings come in spring and its best morning ones in autumn. Venus gets up to about 45° to 47° from the Sun and is the brightest thing in the night sky after the Moon, often mistaken for an aircraft's landing light. Through steady binoculars or a small telescope it shows phases like the Moon.\n\nMars, Jupiter and Saturn orbit outside Earth's orbit and are best at opposition, when Earth passes between them and the Sun: the planet is then closest, brightest, and up all night, rising at sunset. Around opposition each one also appears to move backwards for a while, its retrograde loop. Mars reaches opposition about every 26 months and changes brightness a great deal; the closest oppositions come every 15 to 17 years, as in 2003 and 2018. Jupiter reaches opposition about every 13 months and shines a creamy white; ordinary binoculars held steady show up to four of its large moons as points of light in a line. Saturn reaches opposition about every 12.5 months; it looks like a pale yellow star, and its rings need a small telescope magnifying about 25 times or more.\n\nUranus is just at the limit of the naked eye, around magnitude 5.7, and can be glimpsed under an excellent dark sky if you know exactly where to look. Neptune always needs binoculars or a telescope.",
        astrology: "These five, with the Sun and Moon, are the seven classical planets of astrology, the ones every tradition from Babylon to Renaissance Europe and India worked with. Many technical ideas in astrology come straight from watching them: a planet's retrograde motion, its stations, its rising before the Sun as a morning star or setting after it as an evening star, and being hidden 'under the beams' of the Sun. Folk tradition also knew Venus as the morning and evening star, and a Kentucky love charm used the morning star seen over the right shoulder.",
        preparation_notes: "To pick out a planet, find the ecliptic (the line the Sun and Moon follow), then look for a bright 'star' that is not on your star chart and does not twinkle much. An app or a monthly sky guide will tell you which planets are up tonight. Jupiter's moons change position from night to night.",
        keywords: &[
            "naked-eye planets",
            "visible planets",
            "Venus",
            "Jupiter",
            "Mars",
            "Saturn",
            "Mercury",
            "opposition",
            "greatest elongation",
            "morning star",
            "evening star",
            "Galilean moons",
        ],
        related_slugs: &[
            "kb://stargazing/planet-parades",
            "kb://astronomy/retrograde-and-synodic-cycles",
            "kb://astronomy/planetary-phases-and-seasons",
            "kb://bodies/venus",
            "kb://bodies/jupiter",
            "kb://bodies/mars",
            "kb://bodies/saturn",
            "kb://bodies/mercury",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Mercury's greatest elongation", "≈ 18°–28° from the Sun"),
            FactPair("Venus's greatest elongation", "≈ 45°–47° from the Sun"),
            FactPair("Mars oppositions", "About every 26 months"),
            FactPair("Jupiter oppositions", "About every 13 months"),
            FactPair("Saturn oppositions", "About every 12.5 months"),
            FactPair("Uranus", "≈ magnitude 5.7, at the naked-eye limit"),
        ],
        sources: &[
            "NASA Science — Planets, and What's Up monthly sky guides",
            "Jean Meeus — Astronomical Algorithms (2nd ed., 1998)",
            "Sky & Telescope — planet observing guides",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/eclipses",
        category: "stargazing",
        title: "Watching Eclipses Safely",
        subtitle: "Solar and lunar eclipses, why they happen when they do, and how to protect your eyes",
        symbol: "🌘",
        astronomy: "A solar eclipse happens when the Moon passes in front of the Sun, which can only happen at new Moon. A lunar eclipse happens when the Moon passes through Earth's shadow, which can only happen at full Moon. They do not happen every month because the Moon's orbit is tilted about 5° to Earth's, so the three bodies line up only when a new or full Moon falls near one of the two points where the Moon's path crosses the ecliptic, the lunar nodes. That happens in two eclipse seasons a year, about 173 days apart. Every year has at least two solar eclipses somewhere on Earth, and eclipses repeat in a pattern of about 18 years and 11 days called the saros.\n\nIn a total solar eclipse the Moon covers the Sun completely. For up to about seven and a half minutes, along a narrow path usually a few hundred kilometres wide at most, the sky darkens, bright stars and planets appear, and the Sun's pearly outer atmosphere, the corona, comes into view. Outside the path people see a partial eclipse. When the Moon is near the far point of its orbit it looks too small to cover the Sun, and the eclipse is annular: a ring of Sun stays visible. Coming total solar eclipses include 2 August 2027, across southern Spain, North Africa and the Middle East, and 22 July 2028, across Australia and New Zealand.\n\nIn a total lunar eclipse the Moon usually turns copper or blood-red, because the only sunlight reaching it has been bent through Earth's atmosphere, which filters out the blue, as at sunset. Totality can last up to about an hour and three-quarters, and anyone on the night side of Earth can see it.\n\nEye safety. Never look at the Sun, or at any partial or annular phase of a solar eclipse, without proper protection: it can permanently damage the retina, without pain. Use eclipse glasses or handheld viewers that meet the ISO 12312-2 standard, from a reputable supplier, and check them for scratches. Ordinary sunglasses, even very dark ones, are not safe. Never look through binoculars, a telescope or a camera viewfinder unless it has a certified solar filter fitted over the front; concentrated sunlight can blind instantly and will burn through eclipse glasses. A pinhole projector, or the crescent shadows under a leafy tree, is a safe way to watch indirectly. Only during totality itself, when the Sun is completely covered, is it safe to look with the naked eye, and the glasses must go back on the moment the first bright bead of Sun reappears. Lunar eclipses are completely safe to watch.",
        astrology: "Eclipses are among the oldest omens of all. Babylonian scholars kept eclipse records for centuries and learned to predict them; Chinese court astronomers reported them to the emperor; in Hellenistic and medieval astrology an eclipse was read for the countries and rulers under its sign, and modern astrologers watch eclipses falling on the important degrees of a birth chart. Folk traditions told their own stories: for the Cherokee a great frog tried to swallow the Sun or Moon, and in North Carolina people said the Sun and Moon jumped over each other, or that an eclipse brought storms or a great disaster.",
        preparation_notes: "For a solar eclipse, buy ISO 12312-2 glasses well ahead from a reputable source, and supervise children closely. Check the local times of first contact, totality (if your site is in the path) and last contact, and plan for clouds. For a lunar eclipse, just look up; binoculars make the colour vivid.",
        keywords: &[
            "eclipse",
            "solar eclipse",
            "lunar eclipse",
            "total solar eclipse",
            "annular eclipse",
            "blood Moon",
            "eclipse glasses",
            "ISO 12312-2",
            "eye safety",
            "saros",
            "corona",
        ],
        related_slugs: &[
            "kb://lunations/eclipses",
            "kb://bodies/lunar-nodes",
            "kb://astronomy/syzygy",
            "kb://stargazing/moon-for-observers",
            "kb://traditions/cherokee-sky-lore",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Solar eclipse", "Only at new Moon, near a node"),
            FactPair("Lunar eclipse", "Only at full Moon, near a node"),
            FactPair("Eclipse seasons", "About every 173 days"),
            FactPair("Saros", "≈ 18 years 11 days 8 hours"),
            FactPair("Safe solar viewers", "ISO 12312-2; never ordinary sunglasses"),
            FactPair("Next total solar eclipses", "2 Aug 2027; 22 Jul 2028"),
        ],
        sources: &[
            "NASA Science — Eclipses and Eye Safety",
            "American Astronomical Society — Solar Eclipse Safety",
            "Fred Espenak & Jean Meeus — Five Millennium Canon of Solar Eclipses (NASA, 2006)",
            "ISO 12312-2:2015 — Filters for direct observation of the Sun",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/aurora",
        category: "stargazing",
        title: "Aurora: The Northern and Southern Lights",
        subtitle: "What makes the aurora, where and when to look, and how the forecasts work",
        symbol: "🌠",
        astronomy: "The aurora is light given off high in the atmosphere when charged particles from the Sun, guided by Earth's magnetic field, crash into oxygen and nitrogen. Oxygen glows green, the most common colour, roughly 100 to 250 km up, and red higher still; nitrogen adds blue and purple at the lower edge. The lights usually sit in a ring around each magnetic pole, the auroral oval, so Norway, Iceland, Alaska, northern Canada, Antarctica and the far south of New Zealand and Australia see them most.\n\nWhen the Sun throws out a large cloud of charged gas, a coronal mass ejection, and it strikes Earth, a geomagnetic storm can push the oval far toward the equator. In the Carrington storm of September 1859 aurora was seen in the tropics, and in the storm of 10–11 May 2024 it was photographed across Europe, the southern United States and other places where it is normally never seen. Storms are commonest around the peak of the Sun's roughly 11-year activity cycle and in the years after it.\n\nForecasters use the Kp index, from 0 (quiet) to 9 (extreme), and the NOAA storm scale from G1 to G5. As a rough guide, the higher the Kp, the farther from the poles aurora may be seen. Forecasts are best for the next hour or so, when spacecraft between Earth and the Sun can measure the incoming solar wind.\n\nTo the eye, faint aurora often looks grey or whitish, because our night vision sees colour poorly; a phone or camera exposure of a few seconds records far more colour. Look toward the pole, north in the Northern Hemisphere, from somewhere dark with a low, open horizon, and be patient: aurora comes and goes in surges.",
        astrology: "Before anyone knew its cause, the aurora was a portent. In medieval Europe blood-red skies were read as signs of war, and the belief lasted: in Wake County, North Carolina, northern lights were said to foretell war, the great aurora of 1859 was taken as a sign of coming disaster in the South, and the aurora after the Battle of Fredericksburg in 1862 was read by each army as an omen for its own side.",
        preparation_notes: "Watch a space-weather forecast (such as NOAA's Space Weather Prediction Center) and an aurora alert app. On a storm night, get away from lights, face the pole, and try a few-second phone exposure even if you see only a pale glow.",
        keywords: &[
            "aurora",
            "northern lights",
            "southern lights",
            "aurora borealis",
            "aurora australis",
            "Kp index",
            "geomagnetic storm",
            "solar cycle",
            "coronal mass ejection",
            "space weather",
        ],
        related_slugs: &[
            "kb://bodies/sun",
            "kb://stargazing/dark-skies-and-light-pollution",
            "kb://stargazing/overview",
            "kb://traditions/appalachian-omens",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Green glow", "Oxygen, ≈ 100–250 km up"),
            FactPair("Kp index", "0 (quiet) to 9 (extreme)"),
            FactPair("Solar cycle", "≈ 11 years"),
            FactPair("Great storms", "1–2 Sep 1859 (Carrington); 10–11 May 2024"),
        ],
        sources: &[
            "NOAA Space Weather Prediction Center — Aurora and the Kp index",
            "NASA Science — Aurora",
            "British Geological Survey — Geomagnetism and aurora",
        ],
    },
    ArticleDef {
        slug: "kb://stargazing/beginners-checklist",
        category: "stargazing",
        title: "A Beginner's Night-Sky Checklist",
        subtitle: "What to check, what to bring, and the first sights to find",
        symbol: "✓",
        astronomy: "Before you go. Check the cloud forecast for the hours you will be out. Check the Moon: its phase and its rising and setting times. Check when astronomical night begins, and what is up: which planets are in the sky, and whether a meteor shower, an eclipse or a bright pass of the International Space Station falls that night. Choose a place as dark as you can safely reach, with an open view, ideally the direction you most want to watch.\n\nWhat to bring. A red flashlight, or a white one covered with red film; red light barely disturbs night vision. A star chart or a sky app in its red night mode, with the screen turned all the way down. Warm layers, a hat and something to sit or lie on: you will be still, and it gets colder than you expect. Binoculars if you have them; 7×50 or 10×50 are classic sizes for the sky. Insect repellent in summer, water, and someone to share it with.\n\nGetting your eyes ready. Give your eyes 20 to 30 minutes in the dark without looking at white light, and keep protecting that adaptation. Use averted vision for faint things: look slightly to one side, where the eye's rod cells are more sensitive.\n\nFirst sights for the naked eye: the Moon; any bright planets; the Big Dipper, whose two end stars point to Polaris, the North Star (in the Northern Hemisphere); Orion in winter, with its belt and the hazy Orion Nebula in its sword; the Pleiades star cluster; the Milky Way on a dark night; satellites gliding steadily across the sky; and, from a dark site in autumn, the Andromeda Galaxy as a faint oval smudge. In the Southern Hemisphere, find the Southern Cross, the two Magellanic Clouds, and the great cluster Omega Centauri.\n\nFirst sights with binoculars: craters along the Moon's terminator; Jupiter's four large moons; the Pleiades and the Beehive cluster filling the view with stars; the Orion Nebula; the Double Cluster in Perseus; and the Andromeda Galaxy's bright core. Saturn's rings and Jupiter's cloud bands need a small telescope.",
        astrology: "Many astrologers say that finding the planets in the real sky changes how they read a chart: a 'Venus in Gemini' becomes the brilliant evening star you saw last night. Learning the sky by eye is also how every older tradition began, from the Babylonian watchers to the farmers who learned the Moon's signs by heart before almanacs were common.",
        preparation_notes: "Safety first: tell someone where you are going, stay off private land, carry a charged phone, and never point a laser or any optics at the Sun.",
        keywords: &[
            "stargazing checklist",
            "beginner astronomy",
            "red flashlight",
            "dark adaptation",
            "averted vision",
            "binoculars",
            "Big Dipper",
            "Polaris",
            "Orion",
            "Pleiades",
            "Andromeda Galaxy",
        ],
        related_slugs: &[
            "kb://stargazing/overview",
            "kb://stargazing/twilight-and-darkness",
            "kb://stargazing/moon-for-observers",
            "kb://stargazing/dark-skies-and-light-pollution",
            "kb://stargazing/naked-eye-planets",
            "kb://stargazing/meteor-showers",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Dark adaptation", "20–30 minutes; protect it with red light"),
            FactPair("Classic binoculars", "7×50 or 10×50"),
            FactPair("Farthest easy naked-eye object", "Andromeda Galaxy, ≈ 2.5 million light-years"),
            FactPair("Jupiter's moons", "Visible in steady binoculars"),
        ],
        sources: &[
            "NASA Science — Night Sky Network, observing resources",
            "Sky & Telescope — Getting Started in Astronomy",
            "Terence Dickinson — NightWatch: A Practical Guide to Viewing the Universe (4th ed., 2006)",
        ],
    },
    // ── FRENCH CYCLIC SCHOOL ─────────────────────────────────────────────────
    ArticleDef {
        slug: "kb://traditions/barbault-cyclic-index",
        category: "cycles",
        title: "Barbault's Cyclic Index",
        subtitle: "Adding up the gaps between Jupiter, Saturn, Uranus, Neptune and Pluto as a barometer of world history",
        symbol: "∿",
        astronomy: "The cyclic index is plain arithmetic on the positions of the five slow planets, Jupiter, Saturn, Uranus, Neptune and Pluto. Take their longitudes along the zodiac. For every pair, measure the shorter way around the circle between them, a number from 0° when they are together to 180° when they are opposite. Five planets make ten pairs: Jupiter–Saturn, Jupiter–Uranus, Jupiter–Neptune, Jupiter–Pluto, Saturn–Uranus, Saturn–Neptune, Saturn–Pluto, Uranus–Neptune, Uranus–Pluto and Neptune–Pluto. Add the ten distances together. The sum is the index.\n\nOn paper the index runs from 0° to 1800° (ten pairs of at most 180°). In practice it cannot pass 1080°, because five points on a circle cannot all be opposite one another. Whenever the five are spread evenly enough around the zodiac, the index sits flat at that 1080° ceiling. A low value means the slow planets are bunched together on one side of the zodiac. A high value means they are spread around it.\n\nThe Sun, Moon, Mercury, Venus and Mars are left out on purpose: they move so fast that they would bury the long trend under monthly noise. Even so, the curve is not smooth. Jupiter, the fastest of the five, laps the others about every 12 to 14 years and adds a ripple, while the slow drift of Neptune and Pluto sets a floor that changes only over centuries. Neptune and Pluto, for instance, have stayed roughly 50° to 60° apart, close to a sextile, since the middle of the twentieth century.\n\nIn our own computation from PARABOLA's ephemeris, the deepest trough between 1900 and 2100 comes in late 1983, at about 298°, when the five slow planets were packed into about 60° of the zodiac; an earlier deep trough, about 365°, fell in 1845. Other lows came around 1918 (about 740°), 1943 (about 540°), 1955 (about 555°) and 1997 (about 480°). The lowest stretch of 2000–2100 is a broad trough from 2020 to 2023 that bottoms near 481° in early 2022. In spring 2020 the index stood near 512°, with all five planets inside an arc of about 101°, which matches Barbault's remark that they would gather within about a hundred degrees. At the end of 2026 the index stands near 890°.",
        astrology: "Where it comes from. The index was devised by the French astrologer Henri-Joseph Gouchon in the middle of the twentieth century. André Barbault (1921–2019), the leading figure of French mundane astrology, took it up, tested it against centuries of history and made it famous through books such as Les astres et l'histoire (1967). It is often called Barbault's index, but Gouchon's calculation came first.\n\nHow it was read. Barbault treated the curve as a barometer of collective tension, not a calendar of events. Deep troughs, when the slow planets crowd together and several of their cycles restart at once, he associated with crises: wars, revolutions, economic breakdowns and great upheavals. Peaks, when the planets are spread out and most of their cycles are in their open middle phases, he associated with relative stability and expansion. What mattered was the shape of the curve: how deep a trough went, how fast the index fell into it, and whether it was rising or falling. He did not claim that a low point named a specific event. His most quoted forecast, published in 2011 and 2012, singled out 2020–21, the lowest point of the index in the twenty-first century, when the five slow planets would gather within about a hundred degrees, as a time of serious risk, including the risk of a pandemic.\n\nThe cycles inside it. The index rests on a broader method of the French school: every pair of planets forms a cycle from one conjunction to the next. The conjunction plants the cycle's theme, the opposition is its midpoint and high tide, and the next conjunction renews it; the squares in between are turning points. Barbault tied particular pairs to particular histories. He read the Saturn–Neptune cycle, about 36 years long, against the history of Russia and of Marxism, publishing a first interpretation in 1949 after his brother Armand pointed out the pattern, and forecasting in 1953 a decisive year for the Soviet Union from the conjunction of 1952–53, after those of 1881–82 and 1917. He linked the Saturn–Uranus cycle, about 45 years long, with capitalism and especially with the United States, and the Jupiter–Saturn cycle, about 20 years long, with Europe. The approximate cycle lengths he worked with: Jupiter–Pluto about 12 years, Jupiter–Neptune about 13, Jupiter–Uranus about 14, Jupiter–Saturn about 20, Saturn–Pluto 33 to 38, Saturn–Neptune about 36, Saturn–Uranus about 45, Uranus–Pluto 127 to 140, Uranus–Neptune about 171, and Neptune–Pluto about 492.\n\nRelated methods. Other French astrologers took the same idea into personal life. Yves Christiaen distinguished the static birth chart, which describes what, from cycles and rhythms, which describe when, and drew up an age table of the progressed Moon and the planets' cycles to describe the climate of each stage of life. In wider mundane practice, the same cyclic thinking sits beside the charts cast for the Sun's entry into Aries each year, the Jupiter–Saturn great conjunctions, eclipses, and the long cycles of the outer planets through the signs, which many writers say describe generations only in aggregate, never single persons.\n\nCriticisms and limits. Supporters point to the 2020 forecast and to lows in 1918 and 1943, during the two world wars; critics answer that a crisis can be found somewhere in any decade, so hindsight makes almost any curve look prophetic, and that misses are quietly forgotten. There is no agreed threshold for 'low', and no published controlled test that statisticians accept. The formula gives every pair equal weight, though Jupiter's pairs change in a few years and Neptune–Pluto's over centuries. Taking the shorter distance throws away the difference between a waxing and a waning phase, which the cyclic method itself treats as important. Pluto was found only in 1930 and Neptune in 1846, so the index for earlier centuries is built partly from bodies no one at the time could see. And the stated range of 0° to 1800° is misleading, since the real maximum is 1080°. Barbault's own position was that the index measures a climate and leaves room for human choice.",
        preparation_notes: "In PARABOLA, open Observatory → Cyclic Index (shown with the Mundane lens) for a chart of the index from 1800 to 2100 that you can scrub through, with the share of each of the ten pairs. It uses the formula above; later variants of the index, such as Gouchon's and Ganeau's refinements and an equilibrium index, are historical alternatives and are not computed there. The index is arithmetic on planetary longitudes, so anyone can recompute it and check a published curve. Read it as a historical method of the French mundane school, a way astrologers have described the climate of an era, and not as a forecast of any particular event.",
        keywords: &[
            "Barbault",
            "André Barbault",
            "cyclic index",
            "indice cyclique",
            "planetary cyclic index",
            "Gouchon",
            "mundane astrology",
            "planetary cycles",
            "Saturn–Neptune",
            "Saturn–Uranus",
            "outer planets",
            "world history",
        ],
        related_slugs: &[
            "kb://cycles/great-conjunction",
            "kb://cycles/saturn-neptune",
            "kb://cycles/saturn-pluto",
            "kb://cycles/uranus-pluto",
            "kb://cycles/outer-triple",
            "kb://traditions/outer-planet-epochs",
            "kb://stargazing/planet-parades",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Planets", "Jupiter, Saturn, Uranus, Neptune, Pluto"),
            FactPair("Pairs summed", "10, each 0°–180°"),
            FactPair("Stated range", "0°–1800°"),
            FactPair("Practical maximum", "1080°, flat whenever the five are evenly spread"),
            FactPair("Deepest trough 1900–2100", "Late 1983, ≈ 298°"),
            FactPair("Lowest of 2000–2100", "Early 2022, ≈ 481° (trough 2020–23)"),
            FactPair("End of 2026", "≈ 890°"),
        ],
        sources: &[
            "André Barbault — Les astres et l'histoire (1967)",
            "André Barbault — L'avenir du monde selon l'astrologie (1993)",
            "Henri-Joseph Gouchon — the cyclic index (indice cyclique), as presented by Barbault",
            "Yves Christiaen — writings on cycles and rhythms in astrology",
            "PARABOLA engine — index values computed from its own ephemeris",
            "Contemporary practitioners",
        ],
    },
    ArticleDef {
        slug: "kb://cycles/saturn-neptune",
        category: "cycles",
        title: "Saturn–Neptune Cycle (♄ ☌ ♆)",
        subtitle: "About 36 years from conjunction to conjunction; the cycle André Barbault read against Russian history",
        symbol: "♄☌♆",
        astronomy: "Saturn takes about 29.5 years to circle the zodiac and Neptune about 165, so Saturn catches up with Neptune about every 35.9 years. Because Saturn retrogrades each year, a conjunction can be exact once or three times over a year or so. PARABOLA's ephemeris gives conjunctions in 1846 (three passes, in late Aquarius, the year Neptune was discovered), 1882 (Taurus), 1917 (Leo), 1952–53 (three passes, Libra), 1989 (three passes, Capricorn) and February 2026, at about 1° Aries. The next falls in 2061, in Gemini.",
        astrology: "In modern astrology Saturn stands for structure, limits and hard reality, and Neptune for ideals, dreams, dissolution and the sea. Their meetings are read as times when ideals harden into institutions, or when institutions dissolve; when shared dreams, ideologies and faiths are tested against what is real; and when what seemed solid turns out to be hollow, or the reverse.\n\nThe cycle is best known through André Barbault, who in 1949 began to read it against the history of Russia and of Marxism, after his brother pointed out the pattern. The conjunction of 1881–82 came with the assassination of Tsar Alexander II; that of 1917 with the two Russian revolutions; and in 1953 Barbault wrote that the conjunction of 1952–53 marked a turning point for the Soviet Union; it was the year Stalin died. The next conjunction, in 1989, coincided with the fall of the Berlin Wall and the collapse of the Soviet bloc, and French-school astrologers count it among the cycle's best-known matches. These are correlations that practitioners draw from history; they are not evidence of a cause.",
        preparation_notes: "As with all mundane cycles, read the conjunction together with the squares and opposition that follow it, and with the other slow cycles running at the same time.",
        keywords: &["Saturn-Neptune", "Saturn–Neptune conjunction", "Barbault", "Russia", "1989", "2026", "mundane cycle"],
        related_slugs: &[
            "kb://traditions/barbault-cyclic-index",
            "kb://cycles/great-conjunction",
            "kb://cycles/saturn-pluto",
            "kb://bodies/saturn",
            "kb://bodies/neptune",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Synodic period", "≈ 35.9 years"),
            FactPair("Recent conjunctions", "1952–53, 1989, 2026"),
            FactPair("2026 conjunction", "February, ≈ 1° Aries"),
            FactPair("Next", "2061, Gemini"),
        ],
        sources: &[
            "André Barbault — Les astres et l'histoire (1967)",
            "PARABOLA engine — conjunction dates computed from its own ephemeris",
        ],
    },
    // Entrance to the numerology lens: always listed, carries the disclaimer; the
    // number articles (numerology.rs) appear only once the user turns the lens on.
    ArticleDef {
        slug: "kb://traditions/numerology",
        category: "traditions",
        title: "Numerology (an adjacent system)",
        subtitle: "Number meanings for birth dates and names, Pythagorean and Indian, offered as symbols rather than predictions",
        symbol: "№",
        astronomy: "Number symbolism is old: Pythagorean and later Platonic writers gave numbers qualities, and astrologers still read aspects through the number that divides the circle. Birth-date and name numerology as it is practised today is much newer. The Western, so-called Pythagorean system took shape in the early twentieth century with L. Dow Balliett and later Juno Jordan; it borrows Pythagoras's name, not his methods. The Indian system of Mulank and Bhagyank grew from Cheiro's Book of Numbers (1926), with Rahu and Ketu put in place of the outer planets Cheiro gave to 4 and 7. It is not the number lore of classical Jyotisha: Prasna Marga's Ashtamangala numbers, for example, give 1 to 8 to the Sun, Mars, Jupiter, Mercury, Venus, Saturn, the Moon and Rahu in that order, and B. V. Raman contrasted Hindu number science with the Western habit of assigning numbers to English letters. Some jyotishis reject date numerology outright, pointing out that the calendar date of a birth is a human convention with no astronomical meaning.",
        astrology: "PARABOLA computes a few numbers from a chart's birth date, and from a name only if you type one in. Western (Pythagorean): the Life Path reduces the month, the day and the year separately (keeping 11, 22 and 33), then adds them and reduces again, keeping 11, 22 and 33; adding every digit at once would give different master numbers, so 9 November 2000 is 11 + 9 + 2 = 22 here, not 13 → 4. The birthday number is the day reduced the same way, and a name number totals the letters at A=1 to I=9, starting again at J. Hindu (Indian): the Mulank is the day reduced to one digit, the Bhagyank adds every digit of the full date and reduces it to one digit, master numbers are not kept, and a name number uses the Chaldean letter values, which run from 1 to 8 with no letter worth 9. Each number 1 to 9 has a classical ruler: 1 Sun, 2 Moon, 3 Jupiter, 4 Rahu, 5 Mercury, 6 Venus, 7 Ketu, 8 Saturn, 9 Mars. A chart that records only a year, or a year and month, has no Life Path, and PARABOLA says so rather than guessing. Sidereal charts start on the Hindu numbers and tropical charts on the Western ones; you can switch on the card.",
        preparation_notes: "Please read this before you switch the lens on. Numbers are everywhere, and if you look for patterns in them you will always find some; that is how attention works, not a sign that they mean something. Numerology is a symbolic, cultural practice. It is not a science and it cannot predict anything. Don't make decisions about health, money, relationships or safety from numbers alone. If numbers start to feel like they are sending you messages, or you find yourself checking them and hard to stop, step away from them and talk to someone you trust or to a professional. The lens stays off until you turn it on here and accept this note; it never sends notifications or daily numbers, and you can turn it off at any time.",
        keywords: &[
            "numerology",
            "Numerology",
            "life path",
            "birthday number",
            "name number",
            "Pythagorean",
            "Chaldean",
            "Mulank",
            "Bhagyank",
            "master numbers",
            "adjacent system",
        ],
        related_slugs: &["kb://traditions/tarot", "kb://bodies/sun", "kb://bodies/lunar-nodes"],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Western", "Pythagorean letters A=1 … I=9; masters 11, 22, 33"),
            FactPair("Hindu", "Chaldean letters 1–8; Mulank and Bhagyank, 1–9"),
            FactPair("Status", "Symbolic practice; no predictive evidence"),
        ],
        sources: &[
            "L. Dow Balliett — The Philosophy of Numbers (1908)",
            "Cheiro — Cheiro's Book of Numbers (1926)",
            "Prasna Marga, ch. 7 (Ashtamangala), tr. B. V. Raman",
            "Baldev Bhatia — Microscopy of Astrology, ch. 11 'Numerology'",
            "Robert Hand — Horoscope Symbols (1981), ch. 1 and table of number symbolism",
            "Chiraan, 'Numerology?' (Jyotish blog, 2008), a jyotishi's critique",
        ],
    },
    // ── SYNASTRY: THE ASTROLOGY OF RELATIONSHIPS ────────────────────────────
    ArticleDef {
        slug: "kb://synastry/overview",
        category: "relationships",
        title: "Synastry: Reading Two Charts as One Relationship",
        subtitle: "Overlaying nativities to see how people meet, mix and friction",
        symbol: "☌",
        astronomy: "Two people born hours or years apart see measurably different skies: the Moon moves about 13° per day, so its sign and house shift quickly, while slow planets like Pluto change relationship only over decades. Birth-time uncertainty therefore matters most for Moon-based readings and house overlays, and least for Sun-sign statements.",
        astrology: "Synastry compares two (or more) birth charts to see how people interact, where they agree and clash, and what each chart brings to the meeting. The method overlays one chart on the other and reads the contacts: planets aspecting planets, one person's planets falling in the other's houses, and the signs each planet occupies in the pair. It is popular for love affairs but applies to every bond — business partners, siblings, parent and child, friends and rivals alike.\n\nThe overlay yields many harmonies and contradictions at once, so the reader's judgment decides which contacts matter most. Practitioners disagree about what synastry can promise: some treat it as a window onto how two people converse, others refuse to use it at all, and traditional authors used comparison of nativities to judge whether a match would turn out fortunate. PARABOLA's Synastry suite bundles the whole method — overlay contacts, the classic cross-checks, sign bonds, the scored verdict, and the composite and Davison charts — and always shows its caveats alongside its findings.",
        preparation_notes: "Open a pair in the Synastry suite (Circles → a person → Synastry, or the Dashboard). Both births need dates; birth times unlock house overlays and the classic angle checks.",
        keywords: &["Synastry", "relationship astrology", "overlay", "compatibility", "composite", "Davison"],
        related_slugs: &[
            "kb://synastry/overlay-method",
            "kb://synastry/key-contacts",
            "kb://synastry/composite",
            "kb://synastry/davison",
            "kb://synastry/cautions",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Moon speed", "The Moon covers ~13.2° of ecliptic per day, about its own diameter half an hour later"),
            FactPair("Parallax", "Geocentric planet positions differ by well under a degree between two cities on Earth"),
        ],
        sources: &[
            "Joanna Martine Woolfolk — The Only Astrology Book You'll Ever Need, 'chart comparison' section",
            "James R. Lewis — The Astrology Book: The Encyclopedia of Heavenly Influences, 'synastry'",
            "Astrology Hub — Episode 559: Synastry in Ancient Astrology",
            "Astrology Hub — Episode 0972: Astrology and Relationships: Synastry",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/overlay-method",
        category: "relationships",
        title: "The Overlay Method: Aspects, Houses and Signs",
        subtitle: "How to lay two charts over each other and read what meets",
        symbol: "☍",
        astronomy: "A cross aspect is exact when the two longitudes differ by the aspect angle; its orb measures how far it has to go. Because both positions carry their own uncertainty (retrograde arcs, unknown birth times), a contact only counts as certain when the combined uncertainty still fits inside the orb.",
        astrology: "The classical procedure works in layers. First the degree-based cross aspects: every planet of one chart contacting every planet of the other, read with the same orbs as natal aspects. Beginners are advised to work through these aspects first, then add house overlays and the relationships between house rulers for detail.\n\nSecond, the sign-based layer: aspects between two charts can also be found by counting signs apart — the same sign is a conjunction, two signs a sextile, three a square, four a trine, six an opposition. Hellenistic astrologers held that planets begin aspecting as soon as they enter configured signs, with the relationship growing more intense as the degree aspect turns exact. One sign apart, the semisextile, was read as strain: common ground is lacking.\n\nThird, house overlays: each person's planets falling in the other's houses show where each life is being touched. Planets of the luminaries and lovers landing in the fifth (romance) or seventh (partnership) houses of the host chart are classic indicators of a bond.\n\nPARABOLA computes all three layers, marks time-dependent contacts as uncertain, and weights each contact by the importance of the bodies and the tightness of the orb.",
        preparation_notes: "The suite's Overlay section lists degree contacts first, then sign bonds and house overlays. Unknown birth times leave the house layer empty rather than wrong.",
        keywords: &["overlay", "cross aspects", "sign-based aspects", "house overlay", "counting signs", "semisextile"],
        related_slugs: &[
            "kb://synastry/overview",
            "kb://synastry/key-contacts",
            "kb://aspects/conjunction",
            "kb://aspects/semisextile",
            "kb://traditions/hellenistic-and-medieval-methods",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Orb", "An aspect's orb is the distance from exactness; wider orbs are weaker contacts"),
            FactPair("Sign count", "Counting signs apart: 0 conjunction, 2 sextile, 3 square, 4 trine, 6 opposition"),
        ],
        sources: &[
            "Joanna Martine Woolfolk — The Only Astrology Book You'll Ever Need, 'counting signs for aspects'",
            "Chris Brennan — Hellenistic Astrology: The Study of Fate and Fortune, sign-based aspects and aversion",
            "Astrology Hub — Episode 0972: Astrology and Relationships: Synastry",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/key-contacts",
        category: "relationships",
        title: "The Classic Cross-Checks: Lights, Lovers and Angles",
        subtitle: "Moon on Sun, Sun on Ascendant, Venus with Mars — the oldest readings of a pair",
        symbol: "☉☽",
        astronomy: "Sign contacts between the lights are robust to birth-time error: the Sun changes sign about once a month and the Moon about every 2.5 days, so a same-sign statement survives an hour of uncertainty that would ruin a degree-exact contact.",
        astrology: "Before software, astrologers compared nativities through a short list of time-honoured checks, and the literature agrees on most of them:\n\n• The Sun is the principle of outward expression and the Moon the principle of feeling; comparing their signs is the first step of any chart comparison. A Moon falling in the same sign as the partner's Sun is called a wonderful augury — deep mutual understanding, a strong and lasting bond.\n\n• The Sun in the partner's Ascendant sign suggests personalities mesh and the two think alike; the Sun opposite the Ascendant is also positive, each partner supplying what the other needs or lacks.\n\n• Venus shows the effect one has on others; Mars is the principle of desire and aggression. Venus conjoining the partner's Mars by sign marks a passionate, sexually responsive pair; Mars in the partner's Moon sign is volatile but high-keyed, because emotion and desire are wired together.\n\n• Venus in the partner's Ascendant sign gives lovers who are imaginative and know what pleases each other.\n\nThe older tradition watched the same places for friendship and enmity: the Sun, Moon, Ascendant and Part of Fortune of both nativities, with friendship from their familiarity and estrangement when the luminaries stand in disjunct signs or hard aspect. PARABOLA runs every check in both directions and reports each with its meaning.",
        preparation_notes: "The suite's Classic checks section lists each fired check with a plain-language meaning. They need birth times only for the Ascendant-based ones.",
        keywords: &["Moon on Sun", "Sun on Ascendant", "Venus Mars", "cross-checks", "comparison of nativities", "lights"],
        related_slugs: &[
            "kb://synastry/overlay-method",
            "kb://synastry/overview",
            "kb://bodies/moon",
            "kb://bodies/venus",
            "kb://bodies/mars",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Lunar period", "The Moon's ~27.3-day sidereal period keeps its sign contact stable for days"),
            FactPair("Solar sign", "The Sun occupies each sign about 30 days, so Sun-sign statements are time-tolerant"),
        ],
        sources: &[
            "Joanna Martine Woolfolk — The Only Astrology Book You'll Ever Need, Sun/Moon comparison and marriage checks",
            "Claudius Ptolemy — Tetrabiblos (Ashford tr.), friendship and enmity from the luminaries and Ascendants",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/composite",
        category: "relationships",
        title: "The Composite Chart: The Relationship as a Third Entity",
        subtitle: "Midpoints of two charts make one chart that belongs to neither",
        symbol: "✦",
        astronomy: "The composite is a geometric construction: each body sits at the midpoint of the two longitudes along the shorter arc. It has no observing place and no moment — it cannot be seen in the sky, and positions it shows could never occur in the actual solar system.",
        astrology: "The composite chart combines two people's charts into one by taking the midpoint of each planet's position, producing a third chart that represents the relationship itself. A Sun at 15 Scorpio meeting a Sun at 15 Virgo yields a composite Sun at 15 Libra. It can be made for any two people, not only lovers, and shows the dynamic of whatever exists between them.\n\nThe composite became popular because it offers a quick summation of a relationship, and it can indicate something significant even when the two people's synastry is unremarkable. It is read like a natal chart — its own aspects, its own Mercury retrograde — but it is not a horoscope with a time and place; it is a mathematical statement about the pair. Without a birth time its aspects can still be used, but its houses and Ascendant cannot; and it cannot be relocated trigonometrically — to relocate it, both natal charts must be relocated and re-composited.\n\nPractitioners differ on how far to trust it. Originator John Townley holds that the composite is a genuine mathematical integration, so transits moving from one partner's Sun to the other's act as ordinary midpoints. Others prefer it precisely as an abstraction of midpoint theory rather than a chart cast for another moment. A composite position falling on one partner's natal planet gives that person an extra boost and can shift the power dynamics of the relationship.\n\nPARABOLA builds the composite from midpoint ARMC with the Hand/Townley quadrant resolution, then reads it like a natal chart: its internal aspects and its elemental balance — an air-heavy composite lives in conversation, a water-heavy one merges feelings.",
        preparation_notes: "Toggle the composite in the Synastry suite. It needs both birth places; without birth times, read its planets and aspects but not its houses.",
        keywords: &["composite", "midpoint", "relationship chart", "Townley", "third entity", "element balance"],
        related_slugs: &[
            "kb://synastry/overview",
            "kb://synastry/davison",
            "kb://synastry/timing",
            "kb://aspects/conjunction",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Midpoint rule", "Each composite body lies on the shorter arc between the two natal positions"),
            FactPair("No sky position", "The composite has no location or moment; it is unobservable by definition"),
        ],
        sources: &[
            "John Townley — Projective Astrology (1973); Astrology Hub Episode 128: Composite Charts with Originator John Townley",
            "Astrology Hub — Episode 230: Relationship Astrology for Modern Times with Jes Waldron",
            "James R. Lewis — The Astrology Book, 'composite charts'",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/davison",
        category: "relationships",
        title: "The Davison Chart: A Real Chart for an Unreal Moment",
        subtitle: "Cast for the exact midpoint in time and place between two births",
        symbol: "⏣",
        astronomy: "The Davison chart is computed like any natal chart: for the Julian Day exactly halfway between the two births, at the geodesic midpoint of the two birthplaces. Unlike the composite it corresponds to a real sky at a real moment — just a moment neither person lived through.",
        astrology: "Ronald Davison, president of the Astrological Lodge of London, introduced the Davison chart in his 1977 book on synastry. It takes the midpoint in time and space between two people's births and casts an actual chart there, producing a relationship chart that is neither composite nor natal.\n\nBecause it is a real chart, its outer planets behave like midpoints: Rob Hand held that the Davison chart gives a dependable account of the outer planets, though its remaining content holds less relevance. John Townley stresses that the Davison chart is a time-midpoint chart of something unreal, so its angles are unrelated to either partner. After Townley's composite work, astrologers developed Davison charts and other midpoint approaches as spin-offs.\n\nModern practitioners weigh the two differently: some prefer the midpoint composite for relationship work, others prefer the Davison chart because it is cast for an actual moment. Transits to a Davison chart are one method for timing the course of a relationship, alongside transits to each person's own chart.\n\nPARABOLA casts the Davison chart with a geodesic midpoint of the birthplaces (antipodal locations are refused rather than guessed) and a midpoint UT.",
        preparation_notes: "Enable Davison in the Synastry suite. Both births need known places; the chart is cast at the midpoint of time and place.",
        keywords: &["Davison", "midpoint", "relationship chart", "Davison chart", "timing", "Ronald Davison"],
        related_slugs: &[
            "kb://synastry/composite",
            "kb://synastry/timing",
            "kb://synastry/overview",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Geodesic midpoint", "The halfway place on the globe's surface, not the arithmetic mean of coordinates"),
            FactPair("Antipodal limit", "Two births exactly opposite on Earth have no unique midpoint"),
        ],
        sources: &[
            "Ronald Davison — Synastry (1977); Astrology Hub Episode 165: Synastry: The Astrology of Relationships",
            "Astrology Hub — Episode 128: Composite Charts with Originator John Townley",
            "Astrology Hub — Episode 413: Astrology Chat with Kirah Tabourn",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/timing",
        category: "relationships",
        title: "Timing the Relationship: Transits to the Pair",
        subtitle: "Why relationships surge, stall and renew — and how to look",
        symbol: "♄",
        astronomy: "Transit timing works on three moving targets at once: each partner's natal sky, the composite's midpoint bodies (which move at the average speed of their pair), and the Davison chart cast at the pair's midpoint moment.",
        astrology: "Synastry describes the raw material of a pair, but relationships change: both natals unfold in progressions, which is why an initially easy synastry can sour as the two grow.\n\nFor timing, the tradition reads transits to the relationship itself. A Jupiter transit over the composite benefits both parties through the relationship even if it hits neither natal chart directly; a Pluto transit over composite planets activates that quality in the relationship at a specific time. Transits to a Davison chart are one method for timing the course of a relationship, alongside transits to each person's own chart. Townley's view makes this seamless: because the composite is a genuine integration, a transit moving from one partner's Sun toward the other's acts as an ordinary midpoint transit.\n\nPARABOLA's time tools — transits, progressions and the biwheel scrubber — can be pointed at any pair once the suite has been run.",
        preparation_notes: "Run the suite with composite or Davison enabled, then use the transit tools on the pair's charts; the suite's notes mark which layers are time-dependent.",
        keywords: &["timing", "transits", "composite transits", "Davison transits", "progressed synastry", "Jupiter"],
        related_slugs: &[
            "kb://synastry/composite",
            "kb://synastry/davison",
            "kb://transits/saturn-return",
            "kb://synastry/overview",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Composite motion", "Composite bodies move at the mean speed of the two natal positions"),
            FactPair("Synastry drift", "Progressed natals shift contacts over years, changing what the overlay says"),
        ],
        sources: &[
            "Astrology Hub — Episode 128: Composite Charts with Originator John Townley",
            "Astrology Hub — Episode 413: Astrology Chat with Kirah Tabourn",
            "Astrology Hub — Episode 0721: Cosmic Connection: Love & Harmony",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/vedic-matching",
        category: "relationships",
        title: "Vedic Matching: Guna Milan and the Eight Kutas",
        subtitle: "Thirty-six points of Moon-based compatibility, and the doshas that cancel them",
        symbol: "ॐ",
        astronomy: "Every Vedic matching technique reads the two Moons: their signs (Rashi), their lunar mansions (Nakshatras) and the padas within them. The Moon's ~2.5-day sign transit makes birth time matter more here than in Sun-based Western checks.",
        astrology: "Hindu comparison of charts for marriage rests primarily on the Moon — by sign, constellation and navamsa — judged by criteria based on the two Moons. The best-known scheme is the Ashtakoota, eight kinds of relationship scoring thirty-six points in total: Varna 1, Vashya 2, Tara 3, Yoni 4, Graha Maitri 5, Gana 6, Bhakoot 7 and Nadi 8. Eighteen points is commonly cited as a minimum threshold; twenty-one or more is called a suitable match, and under eighteen a mismatch.\n\nNadi is considered the most important kuta: the three nadis are the three humours — wind, bile and phlegm — and partners of the same temperament should not marry; they should differ. Some texts add exceptions that cancel a dosha, such as the same birth star or long female fingers (Stree-Deergha).\n\nBeyond the kutas, the seventh house is studied with utmost care before matching: its lord, its strength and its connections, combined across both charts. A strong malefic in the seventh affects marital happiness unless a benefic aspects it; Mars in the seventh or eighth draws the closest scrutiny as Kuja Dosha — Mars in the first, second, fourth, seventh, eighth or twelfth house. A horoscope lacking longevity must be rejected even if the seventh house is strong or the kuta units are present.\n\nPARABOLA computes the full thirty-six-point Ashtakoota — including Nadi and Bhakoot doshas with their cancellations — inside the Synastry verdict whenever both Moons are known.",
        preparation_notes: "The suite's verdict carries the guna milan score automatically for any pair with computable Moons; sidereal charts use each chart's own ayanamsa.",
        keywords: &["guna milan", "Ashtakoota", "kuta", "Nadi dosha", "Kuja dosha", "Bhakoot", "matching", "Vedic"],
        related_slugs: &[
            "kb://traditions/ashtakavarga",
            "kb://traditions/dasha-systems",
            "kb://bodies/moon",
            "kb://bodies/mars",
            "kb://synastry/overview",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Point budget", "Varna 1 + Vashya 2 + Tara 3 + Yoni 4 + Maitri 5 + Gana 6 + Bhakoot 7 + Nadi 8 = 36"),
            FactPair("Nadi basis", "Nadi is assigned from the nakshatra and read as temperament: wind, bile or phlegm"),
        ],
        sources: &[
            "B. V. Raman — Muhurta (Electional Astrology), kuta matching",
            "William R. Levacy — Beneath a Vedic Sky, Kuja Dosha and matching",
            "The Art and Science of Vedic Astrology, Vol. 2 (Intermediate), guna milan",
            "Beps Bihari — Esoteric Principles of Vedic Astrology",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/ancient-nativities",
        category: "relationships",
        title: "Comparing Nativities in the Ancient Tradition",
        subtitle: "Ptolemy, the Chaldean Oracles and the wisdom of matching genitures",
        symbol: "𓂀",
        astronomy: "Ancient comparison judged the luminaries' places first — the Sun and Moon by sign, phase and aspect — because those are the only bodies whose positions a naked-eye observer can fix reliably without tables.",
        astrology: "Ancient and medieval authors treated comparison of nativities as a serious branch of the art. Ptolemy held that from the agreement or disagreement of the luminaries and Ascendants of two persons, the love or hatred between them is known; friendship arising from the familiarity of the two luminaries alone, he says, is the best and most secure, and such enmity the worst and most dangerous. Friendship or enmity from the Ascendants arises from pain or pleasure mutually excited; from the Parts of Fortune, on the idea of profit. Great and lasting friendships are judged from the ruling places of both nativities: the Sun, Moon, Ascendant and Part of Fortune.\n\nDivorces on slight pretexts and complete alienations were predicted when the luminaries stand in disjunct signs, or in opposition or square; yet even when the luminaries are not in concord, benefic testimony means the cohabitation is not entirely broken off but renewed. Enmity between nativities is softened and abated when benefics enter upon the configuration.\n\nThe Chaldean tradition added the Parts of love: citing Dorotheus, Hephaestio says to examine where each Lot of Eros lies and which stars behold it to judge friendship, and that equally-ascending signs are sympathetic, especially when the two Lots of Eros fall in them. Cupid's Part should be aspected to the Sun and Moon, above all through trine and sextile, for mutual affection between parents. A surviving board with two concentric zodiacal wheels may have served for synastry or for transits.\n\nThe older authors also asked the practical question Seneca put about choosing a friend: compare the genitures of both and observe what harmony may be found between them — a match is assured when the significators apply by aspect, or dispose of each other, or meet by reception.",
        preparation_notes: "PARABOLA computes all seven Hermetic Lots, including Eros and Fortune, so the ancient checks can be run on any pair; the suite's overlay covers the luminary layer automatically.",
        keywords: &["Ptolemy", "Tetrabiblos", "Lot of Eros", "comparison of nativities", "Hephaestio", "Dorotheus", "luminaries"],
        related_slugs: &[
            "kb://synastry/key-contacts",
            "kb://synastry/overview",
            "kb://traditions/hellenistic-and-medieval-methods",
            "kb://lots/part-of-fortune",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Instruments", "Two concentric zodiac wheels survive from antiquity, usable for pairing charts"),
            FactPair("Lot of Eros", "A Hermetic Lot computed from Ascendant, Sun and Moon — or Venus, in the love variants"),
        ],
        sources: &[
            "Claudius Ptolemy — Tetrabiblos (Ashford tr.), II.13 on friendship and enmity",
            "David Greenbaum — The Daimon in Hellenistic Astrology, on the Lot of Eros in Hephaestio",
            "Astrology Hub — Episode 559: Synastry in Ancient Astrology",
            "Demetra George — Ancient Astrology in Theory and Practice, Vol. 2",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/beyond-romance",
        category: "relationships",
        title: "Synastry Beyond Romance: Family, Friends and Work",
        subtitle: "The same overlay reads any bond — with ethics attached",
        symbol: "⚭",
        astronomy: "A parent and child born twenty-eight years apart have Skies shifted by roughly one full orbit each: the overlay then compares two natals whose slow planets sit in entirely different signs, which is exactly why family patterns repeat and diverge.",
        astrology: "Synastry covers all relationship types — love, business, family, siblings, children, parents, grandparents, neighbours, friends, coworkers and rivals. Overlaying family members' charts reveals repeating placements, such as a person sharing the Sun sign of both parents, and shows where the family bond flows or where it is tense.\n\nParent-child synastry is described as revealing what the birth chart alone cannot: where conflicts arise in the relationship. One author argues the parent's own energy should be understood through the pair before interpreting the child's chart at all. Another holds an ethical caution worth keeping: parent-child synastry should only be done to confirm dynamics already observed, and only when the relationship is not at risk.\n\nThe same overlay reads a business partnership (the composite of two founders is read as the personality of the firm) or a friendship (the ancient authors distinguished friendships of will, of profit, and of mutual pleasure). A child's perception of a parent as overbearing may come from synastry or from the composite intensifying the parent's traits beyond how others see them.\n\nPARABOLA's Circles feature keeps the people you compare in named rings, and the Synastry suite makes no assumption about what the pair is to each other.",
        preparation_notes: "Any two saved charts can be paired — family, colleagues, friends. Use Circles to group the people you compare often.",
        keywords: &["parent-child", "family synastry", "business partnership", "friendship", "ethics", "Circles"],
        related_slugs: &[
            "kb://synastry/overview",
            "kb://synastry/overlay-method",
            "kb://bodies/moon",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Family orbits", "A 28-year gap shifts Saturn by nearly three signs and Pluto by over ten degrees"),
            FactPair("Shared placements", "Children often repeat a parent's planetary signs; overlay makes the repeats visible"),
        ],
        sources: &[
            "Astrology Hub — Episode 559: Synastry in Ancient Astrology",
            "Astrology Hub — Episode 0336: Seeds of Light: Astrology Psychology — Raising Children",
            "Astrology Hub — Episode 528: Childhood Astrology Through the Twelve Houses",
            "Astrology Hub — Episode 273: Astrology Q&A (ethical caution on family readings)",
        ],
    },
    ArticleDef {
        slug: "kb://synastry/cautions",
        category: "relationships",
        title: "How Not to Read Synastry",
        subtitle: "Scores, fates and the judgment the overlay demands",
        symbol: "⚖",
        astronomy: "No measurement in synastry is error-free: unknown birth times widen every Moon-based contact, and year-only births leave whole signs possible. The suite marks such contacts as uncertain instead of pretending precision.",
        astrology: "Synastry describes symbolic dynamics; it does not yield a single compatibility score that decides how people will act, and it cannot promise an outcome. The overlay yields many harmonies and contradictions at once, and the astrologer must judge which are most significant — a list of contacts without judgment is noise.\n\nPractitioners genuinely disagree. Some relationship astrologers refuse the method outright; others report that a synastry reading explained a bond so powerful it changed how they lived. Traditional authors went further and used comparison of nativities to advise on matches themselves, weighing whether a union would prove fortunate — which is why the oldest literature pairs every technique with cautions about the luminaries' condition.\n\nThe healthiest posture the library supports: read synastry as a map of how two temperaments meet — where the bond flows, where it friction, what each brings — and treat every score, including PARABOLA's, as a prompt for conversation rather than a verdict. Relationships live in choices; the chart describes the terrain, not the decision. And when reading for family, confirm what you already see rather than diagnosing what is not at risk.",
        preparation_notes: "Read the suite's notes and caveats with its findings; they mark uncertain contacts and skipped techniques rather than hiding them.",
        keywords: &["cautions", "compatibility score", "ethics", "judgment", "limits", "free will"],
        related_slugs: &[
            "kb://synastry/overview",
            "kb://synastry/overlay-method",
            "kb://traditions/how-we-use-natal-astrology",
        ],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: &[
            FactPair("Uncertainty", "Contact certainty depends on orb plus the combined birth-time uncertainty"),
            FactPair("Score meaning", "PARABOLA's 0–100 score weights body importance, valence and orb tightness — a summary, not a verdict"),
        ],
        sources: &[
            "Astrology Hub — Episode 230: Relationship Astrology for Modern Times with Jes Waldron",
            "Astrology Hub — Episode 1048: Ricky Williams on Using Planetary Patterns",
            "Joanna Martine Woolfolk — The Only Astrology Book You'll Ever Need",
            "Astrology Hub — Episode 273: Astrology Q&A (ethical caution)",
        ],
    },
];

pub const KB_USER_STORE_FILENAME: &str = "knowledge_user.json";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StoredUserArticle {
    pub slug: String,
    #[serde(default = "default_user_cat")]
    pub category: String,
    pub title: String,
    #[serde(default)]
    pub subtitle: String,
    #[serde(default = "default_user_symbol")]
    pub symbol: String,
    pub body: String,
    #[serde(default)]
    pub notes: String,
    #[serde(default)]
    pub traditions: Vec<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub related_slugs: Vec<String>,
    #[serde(default)]
    pub factoids: Vec<TraditionFactoid>,
    #[serde(default)]
    pub created_utc: String,
    #[serde(default)]
    pub updated_utc: String,
}

fn default_user_cat() -> String {
    "user_notes".to_string()
}

fn default_user_symbol() -> String {
    "✎".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StoredAttachedFactoid {
    pub target_slug: String,
    pub factoid: TraditionFactoid,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct UserKnowledgeStore {
    #[serde(default)]
    pub articles: Vec<StoredUserArticle>,
    #[serde(default)]
    pub factoid_additions: Vec<StoredAttachedFactoid>,
}

struct BuiltinLensDef {
    id: &'static str,
    label: &'static str,
    symbol: &'static str,
    description: &'static str,
}

const BUILTIN_TRADITION_LENSES: &[BuiltinLensDef] = &[
    BuiltinLensDef {
        id: "astronomy",
        label: "Astronomy & Science",
        symbol: "🔭",
        description: "NASA / JPL physical metrics, orbital mechanics, and Laminar One optical telemetry.",
    },
    BuiltinLensDef {
        id: "hellenistic",
        label: "Hellenistic",
        symbol: "🏛",
        description: "2nd BCE–7th CE Mediterranean terminology (hairesis/sect, whole-sign houses, kleroi lots, aphesis).",
    },
    BuiltinLensDef {
        id: "medieval",
        label: "Medieval & Traditional",
        symbol: "⚜",
        description: "Classical dignities, terms/bounds, hayz, mutual reception, and Renaissance sources.",
    },
    BuiltinLensDef {
        id: "jewish",
        label: "Jewish & Kabbalistic",
        symbol: "✡",
        description: "Astrology in Jewish life and thought: the Talmud's debate on mazal, Sefer Yetzirah's letters, medieval astrologers such as Abraham ibn Ezra and their critic Maimonides, and the Kabbalists.",
    },
    BuiltinLensDef {
        id: "vedic",
        label: "Vedic / Jyotisha",
        symbol: "ॐ",
        description: "Sidereal rashi frames, ayanamsa models, 27 nakshatras, graha names, and drishti.",
    },
    BuiltinLensDef {
        id: "modern",
        label: "Modern",
        symbol: "✦",
        description: "Post-1781 telescopic outer bodies (Uranus, Neptune, Pluto, Chiron) and archetypal frameworks.",
    },
    BuiltinLensDef {
        id: "uranian",
        label: "Uranian / Cosmobiology",
        symbol: "⌖",
        description: "Hamburg School / Ebertin 90° and 45° dial symmetries, midpoints, and 4th-harmonic axes.",
    },
    BuiltinLensDef {
        id: "mundane",
        label: "Mundane & Cycles",
        symbol: "🌐",
        description: "Secular synodic conjunctions, eclipse series (Saros), solstitial ingresses, and deep-time clusters.",
    },
    BuiltinLensDef {
        id: "financial",
        label: "Financial Astrology",
        symbol: "📈",
        description: "Market cycles and timing techniques from Gann, McWhirter, Bradley and later writers. Never financial or investment advice: it teaches other people's techniques, and how you use them is up to you.",
    },
    BuiltinLensDef {
        id: "medical",
        label: "Medical Astrology",
        symbol: "⚕",
        description: "The Zodiac Man and the old map of signs and planets onto the body, as history. For personal study only; it never replaces modern medicine.",
    },
    BuiltinLensDef {
        id: "stargazing",
        label: "Stargazing",
        symbol: "🌌",
        description: "When and where to look up from your own sky: dark nights, the Milky Way core, planet parades, meteor showers and eclipses, all computed on your device.",
    },
    BuiltinLensDef {
        id: "personal",
        label: "My Notes",
        symbol: "✎",
        description: "Your own contributed Knowledgebase articles, field research, and personal study notes.",
    },
    // Listed only while the human_design experiment is unlocked.
    BuiltinLensDef {
        id: "human_design",
        label: "Human Design (modern synthesis)",
        symbol: "⬡",
        description: "A 1987 system combining the I Ching, the Tree of Life, chakras and Western astrology; shown for exploration, not as a traditional technique.",
    },
    // Listed only while the tarot lens is on.
    BuiltinLensDef {
        id: "tarot",
        label: "Tarot correspondences",
        symbol: "🂠",
        description: "The Golden Dawn's links between the 78 cards and the planets, signs and decans; an adjacent system, cross-referenced rather than practised.",
    },
    // Listed only while the numerology lens is on.
    BuiltinLensDef {
        id: "numerology",
        label: "Numerology",
        symbol: "№",
        description: "Pythagorean and Indian number meanings for birth dates and names; a symbolic adjacent system, not a predictive one.",
    },
];

pub fn normalize_tradition_id(raw: &str) -> String {
    let clean = raw.trim().to_ascii_lowercase();
    match clean.as_str() {
        "science" | "nasa" | "iau" | "astrophysics" | "astronomy & science" => {
            "astronomy".to_string()
        }
        "ancient" | "greco-roman" | "valens" | "ptolemy" => "hellenistic".to_string(),
        "traditional" | "renaissance" | "arabic" | "persian" | "lilly" | "bonatti" => {
            "medieval".to_string()
        }
        "kabbalah" | "kabbalistic" | "jewish-kabbalistic" | "hebrew" | "judaism" => "jewish".to_string(),
        "jyotish" | "jyotisha" | "indian" | "sidereal" => "vedic".to_string(),
        "psychological" | "contemporary" | "humanistic" => "modern".to_string(),
        "cosmobiology" | "hamburg" | "midpoint" | "midpoints" => "uranian".to_string(),
        "historical" | "secular" | "cycles" => "mundane".to_string(),
        "custom" | "mine" | "my notes" | "user" => "personal".to_string(),
        "stargazer" | "night sky" | "observing" => "stargazing".to_string(),
        "human design" | "human-design" | "humandesign" => "human_design".to_string(),
        _ => clean,
    }
}

fn clean_list(items: &[String], normalize_lower: bool) -> Vec<String> {
    let mut out = Vec::new();
    for raw in items {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            continue;
        }
        let val = if normalize_lower {
            normalize_tradition_id(trimmed)
        } else {
            trimmed.to_string()
        };
        if !val.is_empty() && !out.iter().any(|x: &String| x.eq_ignore_ascii_case(&val)) {
            out.push(val);
        }
    }
    out
}

/// The sign each body part belongs to in the classical Zodiac Man, for the medical lens.
const MELOTHESIA: &[(&str, &str)] = &[
    ("aries", "Rules the head and face in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("taurus", "Rules the neck and throat in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("gemini", "Rules the shoulders, arms, hands and lungs in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("cancer", "Rules the chest, breasts and stomach in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("leo", "Rules the heart and upper back in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("virgo", "Rules the intestines in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("libra", "Rules the kidneys and lower back in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("scorpio", "Rules the genitals and bladder in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("sagittarius", "Rules the hips and thighs in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("capricorn", "Rules the knees and bones in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("aquarius", "Rules the shins and ankles in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
    ("pisces", "Rules the feet in the classical Zodiac Man. History and personal study only; never a substitute for medical care."),
];

/// Each sign's Hebrew letter and month in Sefer Yetzirah (chapter 5), for the Jewish lens.
const HEBREW_LETTERS: &[(&str, &str, &str)] = &[
    ("aries", "He (ה)", "Nisan"),
    ("taurus", "Vav (ו)", "Iyar"),
    ("gemini", "Zayin (ז)", "Sivan"),
    ("cancer", "Chet (ח)", "Tammuz"),
    ("leo", "Tet (ט)", "Av"),
    ("virgo", "Yod (י)", "Elul"),
    ("libra", "Lamed (ל)", "Tishrei"),
    ("scorpio", "Nun (נ)", "Cheshvan"),
    ("sagittarius", "Samekh (ס)", "Kislev"),
    ("capricorn", "Ayin (ע)", "Tevet"),
    ("aquarius", "Tsade (צ)", "Shevat"),
    ("pisces", "Qof (ק)", "Adar"),
];

/// One teaching per body for the financial lens: what market astrologers watch, never advice.
const FINANCIAL_FACTOIDS: &[(&str, &str, &str, &str)] = &[
    ("bodies/jupiter", "jupiter", "Jupiter–Saturn cycle", "Market astrologers read the conjunctions of Jupiter and Saturn, about every 20 years, as markers of long business cycles. A technique taught, not advice."),
    ("bodies/saturn", "saturn", "Saturn's cycles", "Saturn's 29.5-year orbit and its cycles with Jupiter and Uranus are read by market astrologers as phases of contraction and restructuring. A technique taught, not advice."),
    ("bodies/moon", "moon", "Lunar phases", "Gann and later traders watched new and full moons as possible short-term turning points; published tests give mixed results. A technique taught, not advice."),
    ("bodies/lunar-nodes", "lunar-nodes", "McWhirter's node cycle", "Louise McWhirter (1938) tied the American business cycle to the nodes' 18.6-year circuit of the zodiac. A technique taught, not advice."),
    ("bodies/mercury", "mercury", "Mercury stations", "Market astrologers watch the stations around each Mercury retrograde as possible reversals and times for errors in data and contracts. A technique taught, not advice."),
    ("bodies/uranus", "uranus", "Uranus cycle", "Some market astrologers link Uranus's 84-year return to the same signs with periods of upheaval in American history and markets. A technique taught, not advice."),
];

/// Medical and Jewish lens cards for a sign page (built in `knowledge_zodiac`).
pub(crate) fn sign_lens_factoids(sign: &str) -> Vec<TraditionFactoid> {
    let mut out = Vec::new();
    if let Some((_, part)) = MELOTHESIA.iter().find(|(s, _)| *s == sign) {
        out.push(bf("medical", sign, "Zodiac Man (melothesia)", part));
    }
    if let Some((_, letter, month)) = HEBREW_LETTERS.iter().find(|(s, ..)| *s == sign) {
        out.push(bf("jewish", sign, "Letter and month in Sefer Yetzirah", &format!("The Book of Formation gives this sign the Hebrew letter {letter} and the month of {month}.")));
    }
    out
}

fn builtin_traditions_and_factoids(
    slug: &str,
    category: &str,
) -> (Vec<String>, Vec<TraditionFactoid>) {
    let mut traditions = vec!["astronomy".to_string()];
    let mut factoids: Vec<TraditionFactoid> = Vec::new();
    let tail = slug.strip_prefix("kb://").unwrap_or(slug);

    match tail {
        "bodies/sun" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "sun", "G2V Solar Anchor", "Fuses ~600M tonnes H/sec; defines the ecliptic plane and 365.2422d tropical seasons."));
            factoids.push(bf("hellenistic", "sun", "Helios (Diurnal Sect Leader)", "Anchors diurnal vs. nocturnal sect (Hairesis); ~15° under beams vs. <1° cazimi center."));
            factoids.push(bf("vedic", "sun", "Surya (Atmakaraka Indicator)", "Observed across 12 solar Makara/Mesha Sankranti sign ingresses in sidereal Panchanga calendars."));
            factoids.push(bf("medieval", "sun", "Domicile in Leo / Exaltation in 19° Aries", "Charioteer of sect; <17′ longitudinal proximity defines Cazimi in medieval dignity texts."));
        }
        "bodies/moon" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern", "mundane"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf(
                "astronomy",
                "moon",
                "Orbital Eccentricity & Nodes",
                "e = 0.0549, 5.145° ecliptic inclination; 29.53d synodic & 27.32d sidereal months.",
            ));
            factoids.push(bf("hellenistic", "moon", "Selene (Nocturnal Sect Luminary)", "Primary indicator alongside Lot of Fortune (Solar-Lunar distance arc mirrored from ASC)."));
            factoids.push(bf("vedic", "moon", "Chandra & 27 Nakshatras", "Seats the birth Nakshatra (~13°20′ arc) and anchors the starting balance of Vimshottari Dasha."));
            factoids.push(bf("medieval", "moon", "Void of Course & Waxing/Waning", "Tracks last applied aspect before sign egress plus Mansion passages and planetary speed."));
        }
        "bodies/mercury" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "mercury", "3:2 Spin-Orbit Resonance", "Always within ~28° solar elongation; three ~22-day apparent retrograde stations yearly."));
            factoids.push(bf("hellenistic", "mercury", "Hermes (Common Sect Adapter)", "Adapts to diurnal sect as morning star (oriental) and nocturnal sect as evening star (occidental)."));
            factoids.push(bf("vedic", "mercury", "Budha", "Swift intellectual & analytical significator linked to Gemini (Mithuna) and Virgo (Kanya)."));
        }
        "bodies/venus" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "venus", "583.92d Synodic Pentagram", "Tracing five synodic inferior conjunctions across 8 Earth years along the ecliptic within ±48° elongation."));
            factoids.push(bf(
                "hellenistic",
                "venus",
                "Aphrodite (Nocturnal Benefic)",
                "Called Phosphoros when rising ahead of sunrise and Hesperos after sunset.",
            ));
            factoids.push(bf("vedic", "venus", "Shukra", "Rules Taurus (Vrishabha) and Libra (Tula) in sidereal Jyotisha; exalted in Pisces."));
        }
        "bodies/earth" => {
            traditions.extend(
                ["astronomy", "mundane", "uranian"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "earth", "23.439° Obliquity & Barycenter", "Defines tropical solstice/equinox zero-points and heliocentric 180° opposite of apparent Sun."));
            factoids.push(bf(
                "uranian",
                "earth",
                "Earth Axis in Cosmobiology",
                "Used alongside Cardinal 0° Aries point to track global terrestrial midpoint axes.",
            ));
        }
        "bodies/mars" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "mars", "779.94d Synodic Cycle", "Exhibits largest angular brightness and retrograde motion swing among classical superior planets."));
            factoids.push(bf("hellenistic", "mars", "Ares (Nocturnal Pole Star-Band)", "Valens and Dorotheus contrast nocturnal moderation versus excess heat in diurnal charts."));
            factoids.push(bf(
                "vedic",
                "mars",
                "Mangala / Kuja",
                "Notable for Graha Drishti 4th & 8th full-strength aspects in Jyotisha.",
            ));
        }
        "bodies/jupiter" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern", "mundane"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "jupiter", "11.862-Year Orbit", "Largest planetary mass anchor in the Solar System; nearly 1 sign (~30°) traversed per year."));
            factoids.push(bf(
                "hellenistic",
                "jupiter",
                "Zeus / Phaethon (Diurnal Benefic)",
                "Anchors 12-year circumambulations and diurnal-sect benefic testimony.",
            ));
            factoids.push(bf(
                "vedic",
                "jupiter",
                "Guru / Brihaspati",
                "Cast full 5th & 9th trinal Graha Drishti aspects in classical Parashari Jyotisha.",
            ));
        }
        "bodies/saturn" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern", "mundane"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "saturn", "29.457-Year Ringed Chronokrator", "26.73° ring-plane tilt cycles edge-on ~twice per orbit; ~30-year return to birth longitude."));
            factoids.push(bf("hellenistic", "saturn", "Kronos (Outermost Classical Boundary)", "Belongs to the diurnal sect; traditionally linked to endurance, bounds, and slow timekeeping."));
            factoids.push(bf("vedic", "saturn", "Shani", "Casts full 3rd & 10th Graha Drishti; Sade Sati tracks Saturn transiting ±1 sign of natal Chandra: a traditionally demanding ~7½-year stretch that rewards patience, discipline and simpler commitments, and then ends."));
            factoids.push(bf(
                "medieval",
                "saturn",
                "Joy in the 12th & Triplicity",
                "Outermost Chaldean sphere in medieval planetary hours and profections.",
            ));
        }
        "bodies/uranus" | "bodies/neptune" | "bodies/pluto" | "bodies/chiron" => {
            traditions.extend(
                ["modern", "uranian", "mundane"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("modern", tail.trim_start_matches("bodies/"), "Telescopic Outer Discovery", "Integrated into modern and evolutionary systems following telescopic discovery post-1781 (or 1977 for Centaur Chiron)."));
            factoids.push(bf(
                "uranian",
                tail.trim_start_matches("bodies/"),
                "Harmonic & Midpoint Sensitive",
                "Keyed prominently on 90° and 45° Cosmobiology dials across generational transits.",
            ));
        }
        "bodies/lunar-nodes" => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("astronomy", "nodes", "18.613-Year Retrograde Precession", "Crossing points where the Moon's 5.145°-inclined orbit pierces the ecliptic plane (Mean vs. True)."));
            factoids.push(bf("vedic", "nodes", "Rahu & Ketu (Chaya Grahas)", "Shadow-point pair treated as primary eclipse and karmic axes in Jyotisha (usually Mean Node)."));
            factoids.push(bf(
                "hellenistic",
                "nodes",
                "Anabibazon & Katabibazon",
                "Ascending and Descending Dragon Head/Tail demarcating eclipse syzygy limits.",
            ));
        }
        s if s.starts_with("astronomy/") => {
            if s.contains("precession") || s.contains("fixed-stars") {
                traditions.extend(
                    ["vedic", "hellenistic", "mundane"]
                        .into_iter()
                        .map(str::to_string),
                );
            }
            if s.contains("syzygy") || s.contains("perigee") || s.contains("retrograde") {
                traditions.extend(
                    ["hellenistic", "medieval", "vedic"]
                        .into_iter()
                        .map(str::to_string),
                );
            }
            factoids.push(bf(
                "astronomy",
                "astro",
                "IAU / JPL Geometry",
                "Grounded in Laminar One / DE441 spherical astronomy and physical telemetry.",
            ));
        }
        s if s.starts_with("transits/") => {
            if s.contains("uranus") || s.contains("chiron") {
                traditions.extend(["modern", "uranian"].into_iter().map(str::to_string));
            } else {
                traditions.extend(
                    ["hellenistic", "medieval", "vedic", "modern"]
                        .into_iter()
                        .map(str::to_string),
                );
            }
            if s.contains("saturn-return") {
                factoids.push(bf("modern", "saturn-ret", "~29.5 & ~59 Year Milestones", "Exact longitudinal crossings (~29.46 yrs) tracked by modern and evolutionary astrologers."));
                factoids.push(bf("hellenistic", "saturn-ret", "Whole-Sign Saturn Transit", "Monitored both by degree exactness and whole-sign return to Saturn's natal zoidion."));
            }
        }
        s if s.starts_with("aspects/") => {
            if s.contains("semisquare") || s.contains("sesqui") || s.contains("custom-harmonic") {
                traditions.extend(["uranian", "modern"].into_iter().map(str::to_string));
                factoids.push(bf("uranian", "octile", "4th / 8th Harmonic Dial Family", "Unifies 45°, 90°, 135°, and 180° aspects onto a single needle on the 90° dial."));
            } else if s.contains("quintile") || s.contains("biquintile") {
                traditions.push("modern".to_string());
                factoids.push(bf("modern", "kepler", "Keplerian Harmonic Aspect", "Proposed by Johannes Kepler (Harmonices Mundi, 1619) from 5-fold circle symmetry."));
            } else {
                traditions.extend(
                    ["hellenistic", "medieval", "vedic", "modern", "uranian"]
                        .into_iter()
                        .map(str::to_string),
                );
                factoids.push(bf("hellenistic", "ptol-asp", "Sign-Based Testimony (Symmartyria)", "Classical Hellenistic geometry evaluated sign intervals alongside exact degree orbs."));
                factoids.push(bf("vedic", "drishti", "Graha Drishti vs. Angular Aspects", "Alongside Tajika exact aspects, Parashari Jyotisha assigns asymmetric planetary glances (7th full + Mars/Jupiter/Saturn specials)."));
            }
        }
        s if s.starts_with("lunations/") => {
            traditions.extend(
                ["hellenistic", "medieval", "vedic", "modern", "mundane"]
                    .into_iter()
                    .map(str::to_string),
            );
            factoids.push(bf("vedic", "tithi", "Tithi (12° Elongation Steps)", "30 Vedic lunar Tithis advance every 12° of Moon−Sun elongation, structuring Panchanga timing."));
            factoids.push(bf("hellenistic", "prenatal-syz", "Prenatal Syzygy (SAN)", "Prior New or Full Moon before birth serves as a pivotal anchor in Ptolemaic Hellenistic doctrine."));
        }
        s if s.starts_with("cycles/") => {
            traditions.extend(["mundane", "modern"].into_iter().map(str::to_string));
            if s.contains("great-conjunction") {
                traditions.extend(
                    ["hellenistic", "medieval", "vedic"]
                        .into_iter()
                        .map(str::to_string),
                );
                factoids.push(bf("medieval", "al-kindi", "Triplicity Mutation Epochs (~200 yrs)", "Tracked by Al-Kindi, Abu Ma'shar, and Masha'allah as Jupiter–Saturn shifts elemental triplicities."));
            }
        }
        "traditions/sect-hairesis" | "traditions/thema-mundi" => {
            traditions = vec![
                "hellenistic".to_string(),
                "medieval".to_string(),
                "astronomy".to_string(),
            ];
        }
        "traditions/jewish-and-kabbalistic-astrology" => {
            traditions = vec!["jewish".to_string(), "medieval".to_string(), "astronomy".to_string()];
        }
        "traditions/zodiacal-releasing" => {
            traditions = vec!["hellenistic".to_string(), "astronomy".to_string()];
        }
        "traditions/nakshatras-lunar-mansions"
        | "traditions/ayanamsa-sidereal-zodiac"
        | "traditions/vimshottari-dasha"
        | "traditions/vedic-square-charts" => {
            traditions = vec!["vedic".to_string(), "astronomy".to_string()];
            if tail.ends_with("vimshottari-dasha") {
                factoids.push(bf(
                    "vedic",
                    "dasha-unclipped-balance",
                    "Virtual-Start Sub-Period Partitioning",
                    "Child Antardashas always divide the full unclipped Mahadasha duration from its virtual start in the birth Nakshatra, preserving exact birth-balance boundaries.",
                ));
            }
            if tail.ends_with("vedic-square-charts") {
                factoids.push(bf(
                    "vedic",
                    "north-vs-south-rashi",
                    "Fixed Houses (North) vs. Fixed Signs (South)",
                    "North Indian charts orient immediately by angular Kendras from Lagna, while South Indian charts preserve eternal seasonal sign relationships at a glance.",
                ));
            }
        }
        "traditions/uranian-midpoints-90-dial" => {
            traditions = vec![
                "uranian".to_string(),
                "modern".to_string(),
                "astronomy".to_string(),
            ];
        }
        "traditions/essential-dignities-receptions" => {
            traditions = vec![
                "medieval".to_string(),
                "hellenistic".to_string(),
                "astronomy".to_string(),
            ];
        }
        "traditions/outer-planet-epochs" => {
            traditions = vec![
                "modern".to_string(),
                "mundane".to_string(),
                "astronomy".to_string(),
            ];
        }
        "traditions/mc-vs-midheaven" => {
            traditions = vec![
                "hellenistic".to_string(),
                "medieval".to_string(),
                "modern".to_string(),
                "astronomy".to_string(),
            ];
            factoids.push(bf(
                "hellenistic",
                "mc-place",
                "Midheaven = the 10th Sign",
                "Career and reputation are read from the 10th whole sign; the MC degree adds emphasis to whichever sign it falls in.",
            ));
            factoids.push(bf(
                "medieval",
                "mc-cusp",
                "MC = 10th House Cusp",
                "Quadrant systems (Alchabitius, Regiomontanus) start the 10th house at the MC degree, so place and degree coincide.",
            ));
        }
        "traditions/annual-profections" => {
            traditions = vec![
                "hellenistic".to_string(),
                "medieval".to_string(),
                "vedic".to_string(),
                "astronomy".to_string(),
            ];
            factoids.push(bf(
                "hellenistic",
                "profections-lord",
                "Lord of the Year (Time Lord)",
                "Domicile ruler of the profected whole-sign house governs annual topics alongside any natal planets situated there.",
            ));
            factoids.push(bf(
                "vedic",
                "profections-muntha",
                "Muntha (Varshaphala Annual Sign)",
                "Tajika annual solar-return charts advance the natal ascendant 1 sign per completed year identically to Hellenistic profections.",
            ));
        }
        "traditions/firdaria-time-lords" => {
            traditions = vec![
                "medieval".to_string(),
                "hellenistic".to_string(),
                "astronomy".to_string(),
            ];
            factoids.push(bf(
                "medieval",
                "firdaria-bonatti",
                "Abu Ma'shar / Al-Biruni vs. Bonatti Night Chart",
                "Abu Ma'shar and Al-Biruni place North/South Nodes at Ages 70–75 in both sects; Guido Bonatti shifts nocturnal Nodes to Ages 39–44 after Mars.",
            ));
            factoids.push(bf(
                "hellenistic",
                "firdaria-sect",
                "Sect-Split Inheritance",
                "Diurnal charts begin with Helios (Sun 10y); nocturnal charts begin with Selene (Moon 9y), echoing Hellenistic Hairesis.",
            ));
        }
        "traditions/decans-faces" => {
            traditions = vec![
                "hellenistic".to_string(),
                "medieval".to_string(),
                "vedic".to_string(),
                "modern".to_string(),
                "astronomy".to_string(),
            ];
            factoids.push(bf(
                "hellenistic",
                "decan-chaldean-faces",
                "Chaldean Faces (+1 Minor Dignity)",
                "Starting from Mars at 0°–9° Aries, decan rulers repeat every 70° down the Chaldean sphere ladder (♄ ♃ ♂ ☉ ♀ ☿ ☽), ending with Mars at 20°–29° Pisces.",
            ));
            factoids.push(bf(
                "vedic",
                "decan-drekkana",
                "Drekkana (D-3 Divisional Chart)",
                "Parashara assigns each 10° decan to the 1st, 5th, and 9th signs of the same element, mapping courage, siblings, and initiative.",
            ));
            factoids.push(bf(
                "modern",
                "decan-triplicity",
                "Triplicity Element Shading",
                "Modern western textbooks shade Decan I with the home sign, Decan II with the second sign of the same element, and Decan III with the third.",
            ));
        }
        "traditions/human-design" => {
            traditions = vec!["modern".to_string()];
        }
        "traditions/sabian-symbols" => {
            traditions = vec!["modern".to_string(), "astronomy".to_string()];
            factoids.push(bf(
                "modern",
                "sabian-ceiling-rule",
                "1-Based Degree Rounding Rule",
                "Just as a person in their first year spans age 0..1 as their 1st year of life, 0°00′–0°59′59″ of a sign corresponds to Sabian Degree 1°.",
            ));
            factoids.push(bf(
                "modern",
                "sabian-polarity-axes",
                "180° Opposition Polarities",
                "Each Sabian degree pairs naturally with the degree directly 180° opposite across the wheel (e.g., 15° Leo <-> 15° Aquarius) to balance individual versus collective emphasis.",
            ));
            factoids.push(bf(
                "astronomy",
                "sabian-pd-plates",
                "Verified Public Domain Artwork",
                "Illustrated cleanly with pre-1929 Public Domain engravings by Andreas Cellarius (1660) and Sidney Hall's Urania's Mirror (1824) alongside newly authored FOSS interpretations.",
            ));
        }
        _ => {}
    }
    let naked_eye_body = matches!(
        tail,
        "bodies/sun" | "bodies/moon" | "bodies/mercury" | "bodies/venus" | "bodies/mars" | "bodies/jupiter" | "bodies/saturn"
    );
    if naked_eye_body || ["astronomy/", "comets/", "lunations/"].iter().any(|p| tail.starts_with(p)) {
        traditions.push("stargazing".to_string());
    }
    match tail {
        "traditions/financial-astrology" => traditions.push("financial".to_string()),
        "traditions/medical-astrology" => traditions.push("medical".to_string()),
        // The almanac signs descend from medieval elections and the Zodiac Man.
        "traditions/appalachian-almanac-lore" | "traditions/planting-by-the-signs" => {
            traditions.push("medieval".to_string())
        }
        "traditions/man-of-signs" => traditions.extend(["medieval".to_string(), "medical".to_string()]),
        "traditions/barbault-cyclic-index" | "cycles/saturn-neptune" => traditions.push("mundane".to_string()),
        "traditions/how-we-use-natal-astrology" => traditions = ["hellenistic", "medieval", "vedic", "modern"]
            .into_iter()
            .map(str::to_string)
            .collect(),
        t if t.starts_with("stargazing/") => traditions.push("stargazing".to_string()),
        _ => {}
    }
    if let Some(&(_, key, term, text)) = FINANCIAL_FACTOIDS.iter().find(|(s, ..)| *s == tail) {
        traditions.push("financial".to_string());
        factoids.push(bf("financial", key, term, text));
    }
    let mut dedup_trad = Vec::new();
    for t in traditions {
        if !dedup_trad.contains(&t) {
            dedup_trad.push(t);
        }
    }
    let _ = category;
    (dedup_trad, factoids)
}

/// Links into the Argumentarium, where specific arguments against astrology get answered, can be
/// written into articles before its pages exist; each one stays hidden until its article does.
const UNWRITTEN_SECTION: &str = "kb://argumentarium/";

fn to_article(def: &ArticleDef) -> KnowledgeArticle {
    let (traditions, mut factoids) = builtin_traditions_and_factoids(def.slug, def.category);
    factoids.extend(crate::knowledge_gemstones::factoids_for(def.slug));
    KnowledgeArticle {
        expansion: kb_expansions().get(def.slug).cloned(),
        slug: def.slug.to_string(),
        category: def.category.to_string(),
        title: def.title.to_string(),
        subtitle: def.subtitle.to_string(),
        symbol: def.symbol.to_string(),
        astronomy: def.astronomy.to_string(),
        astrology: def.astrology.to_string(),
        preparation_notes: def.preparation_notes.to_string(),
        keywords: def.keywords.iter().map(|s| (*s).to_string()).collect(),
        related_slugs: def
            .related_slugs
            .iter()
            .filter(|s| !s.starts_with(UNWRITTEN_SECTION) || ARTICLES.iter().any(|d| d.slug == **s))
            .map(|s| (*s).to_string())
            .collect(),
        preset_query_key: def.preset_query_key.map(str::to_string),
        image_asset: def.image_asset.map(str::to_string),
        nasa_id: def.nasa_id.map(str::to_string),
        nasa_credit: def.nasa_credit.map(str::to_string),
        nasa_url: def.nasa_url.map(str::to_string),
        science_facts: def
            .science_facts
            .iter()
            .map(|f| ScienceFact {
                label: f.0.to_string(),
                value: f.1.to_string(),
            })
            .collect(),
        sources: def.sources.iter().map(|s| (*s).to_string()).collect(),
        deep_link_uri: make_knowledge_deep_link(def.slug),
        traditions,
        user_tags: Vec::new(),
        factoids,
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

// ── PROCEDURAL YEARS-OF-LIFE ENCYCLOPEDIA (AGES 0..=120) ──────────────────────

fn ordinal_en(n: u32) -> String {
    let mod100 = n % 100;
    let suffix = if (11..=13).contains(&mod100) {
        "th"
    } else {
        match n % 10 {
            1 => "st",
            2 => "nd",
            3 => "rd",
            _ => "th",
        }
    };
    format!("{n}{suffix}")
}

pub use crate::tropical::timing::{
    BONATTI_NOCTURNAL_FIRDARIA, DIURNAL_FIRDARIA, NOCTURNAL_FIRDARIA, PROFECTION_HOUSES,
    compute_firdaria_for_year,
};

struct AgeTransitHit {
    headline: String,
    badge: String,
    related_slug: Option<&'static str>,
    is_major_milestone: bool,
}

struct OrbitalMilestoneRule {
    period_years: f64,
    fraction: f64,
    window_radius: f64,
    prefix: &'static str,
    badge_label: &'static str,
    related_slug: Option<&'static str>,
    major_milestone: bool,
}

const fn rule(
    period_years: f64,
    fraction: f64,
    window_radius: f64,
    prefix: &'static str,
    badge_label: &'static str,
    related_slug: Option<&'static str>,
    major_milestone: bool,
) -> OrbitalMilestoneRule {
    OrbitalMilestoneRule {
        period_years,
        fraction,
        window_radius,
        prefix,
        badge_label,
        related_slug,
        major_milestone,
    }
}

const ORBITAL_MILESTONE_RULES: &[OrbitalMilestoneRule] = &[
    // Jupiter (~11.862y)
    rule(
        11.8622,
        0.0,
        0.95,
        "Jupiter Return",
        "Jupiter Return",
        Some("kb://transits/jupiter-return"),
        true,
    ),
    rule(
        11.8622,
        0.5,
        0.55,
        "Jupiter Opposition",
        "Jupiter Opp.",
        Some("kb://transits/jupiter-return"),
        false,
    ),
    rule(
        11.8622,
        0.25,
        0.50,
        "Jupiter Opening Square",
        "Jupiter Square",
        Some("kb://bodies/jupiter"),
        false,
    ),
    rule(
        11.8622,
        0.75,
        0.50,
        "Jupiter Closing Square",
        "Jupiter Square",
        Some("kb://bodies/jupiter"),
        false,
    ),
    // Lunar Nodes (~18.613y)
    rule(
        18.613,
        0.0,
        0.95,
        "Lunar Nodal Return",
        "Nodal Return",
        Some("kb://transits/nodal-return"),
        true,
    ),
    rule(
        18.613,
        0.5,
        0.60,
        "Inverse Nodal Return",
        "Inverse Nodes",
        Some("kb://transits/nodal-reversal"),
        true,
    ),
    rule(
        18.613,
        0.25,
        0.50,
        "Nodal Bending / Square (1st Quarter)",
        "Nodal Square",
        Some("kb://bodies/lunar-nodes"),
        false,
    ),
    rule(
        18.613,
        0.75,
        0.50,
        "Nodal Bending / Square (3rd Quarter)",
        "Nodal Square",
        Some("kb://bodies/lunar-nodes"),
        false,
    ),
    // Secondary Progressed Moon (~27.322y) & Progressed Lunation (~29.531y)
    rule(
        27.32166,
        0.0,
        0.60,
        "Progressed Moon Return",
        "Prog. Moon Return",
        Some("kb://bodies/moon"),
        true,
    ),
    rule(
        27.32166,
        0.5,
        0.55,
        "Progressed Moon Opposition",
        "Prog. Moon Opp.",
        Some("kb://bodies/moon"),
        false,
    ),
    rule(
        27.32166,
        0.25,
        0.50,
        "Progressed Moon Waxing Square",
        "Prog. Moon Sq.",
        Some("kb://bodies/moon"),
        false,
    ),
    rule(
        27.32166,
        0.75,
        0.50,
        "Progressed Moon Waning Square",
        "Prog. Moon Sq.",
        Some("kb://bodies/moon"),
        false,
    ),
    rule(
        29.53059,
        0.0,
        0.55,
        "Progressed Synodic Lunation Reset",
        "Prog. Lunation",
        Some("kb://lunations/new-moon"),
        true,
    ),
    // Saturn (~29.457y)
    rule(
        29.457,
        0.0,
        1.25,
        "Saturn Return",
        "Saturn Return",
        Some("kb://transits/saturn-return"),
        true,
    ),
    rule(
        29.457,
        0.5,
        0.90,
        "Saturn Opposition",
        "Saturn Opp.",
        Some("kb://transits/saturn-opposition"),
        true,
    ),
    rule(
        29.457,
        0.25,
        0.75,
        "Saturn Opening Square",
        "Saturn Square",
        Some("kb://transits/saturn-square"),
        true,
    ),
    rule(
        29.457,
        0.75,
        0.75,
        "Saturn Closing Square",
        "Saturn Square",
        Some("kb://transits/saturn-square"),
        true,
    ),
    // Uranus (~84.02y)
    rule(
        84.02,
        0.25,
        1.10,
        "Uranus Opening Square",
        "Uranus Square",
        Some("kb://bodies/uranus"),
        true,
    ),
    rule(
        84.02,
        1.0 / 3.0,
        1.0,
        "Uranus Opening Trine",
        "Uranus Trine",
        Some("kb://bodies/uranus"),
        false,
    ),
    rule(
        84.02,
        0.5,
        1.60,
        "Uranus Opposition",
        "Uranus Opp.",
        Some("kb://transits/uranus-opposition"),
        true,
    ),
    rule(
        84.02,
        2.0 / 3.0,
        1.0,
        "Uranus Closing Trine",
        "Uranus Trine",
        Some("kb://bodies/uranus"),
        false,
    ),
    rule(
        84.02,
        0.75,
        1.10,
        "Uranus Closing Square",
        "Uranus Square",
        Some("kb://bodies/uranus"),
        true,
    ),
    rule(
        84.02,
        0.0,
        1.50,
        "Uranus Return",
        "Uranus Return",
        Some("kb://bodies/uranus"),
        true,
    ),
    // Neptune (~164.79y)
    rule(
        164.79,
        1.0 / 6.0,
        1.0,
        "Neptune Opening Sextile",
        "Neptune Sextile",
        Some("kb://bodies/neptune"),
        false,
    ),
    rule(
        164.79,
        0.25,
        1.50,
        "Neptune Opening Square",
        "Neptune Square",
        Some("kb://bodies/neptune"),
        true,
    ),
    rule(
        164.79,
        1.0 / 3.0,
        1.50,
        "Neptune Opening Trine",
        "Neptune Trine",
        Some("kb://bodies/neptune"),
        false,
    ),
    rule(
        164.79,
        0.5,
        1.80,
        "Neptune Opposition",
        "Neptune Opp.",
        Some("kb://bodies/neptune"),
        true,
    ),
    rule(
        164.79,
        2.0 / 3.0,
        1.50,
        "Neptune Closing Trine",
        "Neptune Trine",
        Some("kb://bodies/neptune"),
        false,
    ),
];

fn collect_age_transit_hits(age: u32) -> Vec<AgeTransitHit> {
    let mut hits = Vec::new();
    let yr_start = age as f64;
    let yr_end = (age + 1) as f64;
    let yr_mid = yr_start + 0.5;

    if age == 0 {
        hits.push(AgeTransitHit {
            headline: "Birth Epoch (Radix Solar Alignment — Year 1 begins)".to_string(),
            badge: "Birth Epoch".to_string(),
            related_slug: Some("kb://transits/solar-return"),
            is_major_milestone: true,
        });
        return hits;
    }

    // Annual Solar Return
    hits.push(AgeTransitHit {
        headline: format!(
            "{} Solar Return (birthday annual revolution)",
            ordinal_en(age)
        ),
        badge: format!("{} Solar Return", ordinal_en(age)),
        related_slug: Some("kb://transits/solar-return"),
        is_major_milestone: false,
    });

    // Venus 8-Year Star-Point Resonance (5 synodic cycles = 8 Earth years)
    if age % 8 == 0 {
        let pentagrams = age / 8;
        hits.push(AgeTransitHit {
            headline: format!(
                "{} Venus Star-Point Return ({}× 5-petal synodic pentagram)",
                ordinal_en(pentagrams),
                pentagrams
            ),
            badge: "Venus Star Point".to_string(),
            related_slug: Some("kb://bodies/venus"),
            is_major_milestone: true,
        });
    } else if age % 4 == 0 {
        hits.push(AgeTransitHit {
            headline: "Venus 4-Year Synodic Half-Cycle (inverted inferior/superior phase)"
                .to_string(),
            badge: "Venus Half-Cycle".to_string(),
            related_slug: Some("kb://bodies/venus"),
            is_major_milestone: false,
        });
    }

    // Metonic 19-year Lunar-Solar birthday phase alignment
    if age % 19 == 0 {
        hits.push(AgeTransitHit {
            headline: format!(
                "{} Metonic Cycle (Moon phase & sign align closely with birth birthday)",
                ordinal_en(age / 19)
            ),
            badge: "Metonic 19y".to_string(),
            related_slug: Some("kb://astronomy/syzygy"),
            is_major_milestone: true,
        });
    }

    // Mars Orbital Return (~1.8808y, plus ~15/32/47/64y synodic-birthday alignments)
    let mars_k_min = ((yr_start / 1.880815).floor() as i32).max(1) as u32;
    for k in mars_k_min..=mars_k_min + 1 {
        let target = k as f64 * 1.880815;
        if target >= yr_start && target < yr_end {
            let birthday_sync = matches!(age, 15 | 17 | 32 | 47 | 64 | 79 | 96 | 111);
            hits.push(AgeTransitHit {
                headline: if birthday_sync {
                    format!(
                        "{} Mars Orbital Return + ~{age}-Year Synodic-Solar Alignment (~{target:.1}y)",
                        ordinal_en(k)
                    )
                } else {
                    format!("{} Mars Orbital Return (~{target:.1}y)", ordinal_en(k))
                },
                badge: if birthday_sync {
                    "Mars Synodic Return".to_string()
                } else {
                    "Mars Return".to_string()
                },
                related_slug: Some("kb://transits/mars-return"),
                is_major_milestone: birthday_sync,
            });
            break;
        }
    }

    // Standard periodic rules (Jupiter, Nodes, Progressed Moon/Lunation, Saturn, Uranus, Neptune)
    for rule in ORBITAL_MILESTONE_RULES {
        let approx_k = ((yr_mid / rule.period_years) - rule.fraction)
            .round()
            .max(0.0) as u32;
        for k in approx_k.saturating_sub(1)..=approx_k + 1 {
            if k == 0 && rule.fraction == 0.0 {
                continue;
            }
            let target = (k as f64 + rule.fraction) * rule.period_years;
            if (target - yr_mid).abs() <= rule.window_radius {
                let pass_tag = if target >= yr_start && target < yr_end {
                    format!("peak ~{target:.1}y")
                } else if target > yr_mid {
                    format!("approaching shadow; exact ~{target:.1}y")
                } else {
                    format!("retrograde/integration pass; exact ~{target:.1}y")
                };
                let cycle_prefix = if rule.fraction == 0.0 {
                    format!("{} {}", ordinal_en(k), rule.prefix)
                } else if k > 0 && rule.period_years < 50.0 {
                    format!("{} (Cycle #{})", rule.prefix, k + 1)
                } else {
                    rule.prefix.to_string()
                };
                hits.push(AgeTransitHit {
                    headline: format!("{cycle_prefix} ({pass_tag})"),
                    badge: rule.badge_label.to_string(),
                    related_slug: rule.related_slug,
                    is_major_milestone: rule.major_milestone,
                });
                break;
            }
        }
    }

    // Elliptical Chiron (~50.42y mean, ~49-51y 1st Return; e=0.379 gives cohort-wide opposition spread)
    if (49..=51).contains(&age) || (100..=102).contains(&age) {
        let num = if age < 75 { "1st" } else { "2nd" };
        let phase = match age {
            49 | 100 => "entering return corridor (varies by birth decade)",
            50 | 101 => "peak Chiron Return corridor",
            _ => "separating return pass",
        };
        hits.push(AgeTransitHit {
            headline: format!("{num} Chiron Return ({phase})"),
            badge: "Chiron Return".to_string(),
            related_slug: Some("kb://transits/chiron-return"),
            is_major_milestone: true,
        });
    } else if (20..=25).contains(&age) {
        hits.push(AgeTransitHit {
            headline:
                "Chiron Opposition Corridor (~19–26y depending on elliptical perihelion cohort)"
                    .to_string(),
            badge: "Chiron Opp. Window".to_string(),
            related_slug: Some("kb://bodies/chiron"),
            is_major_milestone: false,
        });
    }

    // Elliptical Pluto (~247.94y, e=0.249 cohort windows)
    if (37..=43).contains(&age) {
        hits.push(AgeTransitHit {
            headline: "Pluto Square Nativity Corridor (~36–43y for late-20th-c. fast-perihelion cohorts; ~44–50y otherwise)".to_string(),
            badge: "Pluto Square Window".to_string(),
            related_slug: Some("kb://bodies/pluto"),
            is_major_milestone: true,
        });
    } else if (55..=62).contains(&age) {
        hits.push(AgeTransitHit {
            headline: "Pluto Opening Trine Corridor (cohorts born near 1989 Scorpio perihelion)"
                .to_string(),
            badge: "Pluto Trine Window".to_string(),
            related_slug: Some("kb://bodies/pluto"),
            is_major_milestone: false,
        });
    } else if (82..=92).contains(&age) {
        hits.push(AgeTransitHit {
            headline: "Pluto Opposition Corridor (fast-perihelion cohorts)".to_string(),
            badge: "Pluto Opp. Window".to_string(),
            related_slug: Some("kb://bodies/pluto"),
            is_major_milestone: false,
        });
    }

    // Symbolic Solar Arc / 1°-per-year directional landmarks
    if let Some((deg, aspect)) = match age {
        30 => Some((30, "Semisextile (+1 Sign Arc)")),
        45 => Some((45, "Semisquare Arc")),
        60 => Some((60, "Sextile (+2 Signs Arc)")),
        72 => Some((72, "Quintile Arc")),
        90 => Some((90, "Square (+3 Signs Arc)")),
        120 => Some((120, "Trine (+4 Signs Arc)")),
        _ => None,
    } {
        hits.push(AgeTransitHit {
            headline: format!(
                "Solar Arc ~{deg}° {aspect} (every natal planet & angle shifts +{deg}°)"
            ),
            badge: format!("Solar Arc {deg}°"),
            related_slug: None,
            is_major_milestone: deg == 30 || deg == 60 || deg == 90,
        });
    }

    hits
}

fn orbital_phase_summary(age: f64, period: f64) -> String {
    let cycles = age / period;
    let deg = (cycles.fract() * 360.0).rem_euclid(360.0);
    format!("{cycles:.2} orbits ({deg:.0}° phase)")
}

fn build_year_of_life_article(age: u32) -> KnowledgeArticle {
    let house_idx = (age % 12) as usize;
    let prof = &PROFECTION_HOUSES[house_idx];
    let prof_cycle = (age / 12) + 1;
    let day_fird = compute_firdaria_for_year(age, &DIURNAL_FIRDARIA);
    let night_fird = compute_firdaria_for_year(age, &NOCTURNAL_FIRDARIA);
    let bonatti_night = compute_firdaria_for_year(age, &BONATTI_NOCTURNAL_FIRDARIA);
    let hits = collect_age_transit_hits(age);

    let milestone_badges: Vec<&str> = hits
        .iter()
        .filter(|h| h.is_major_milestone)
        .map(|h| h.badge.as_str())
        .collect();
    let mut headline_parts = vec![
        format!("{} House Profection", prof.ordinal),
        format!("Day: {}", day_fird.short_label),
        format!("Night: {}", night_fird.short_label),
    ];
    if !milestone_badges.is_empty() {
        headline_parts.push(milestone_badges.join(" • "));
    }
    let subtitle = headline_parts.join(" • ");

    let active_summary_list: String = hits
        .iter()
        .map(|h| format!("• {}", h.headline))
        .collect::<Vec<_>>()
        .join("\n");

    let age_f = age as f64;
    let saturn_phase = orbital_phase_summary(age_f, 29.457);
    let jupiter_phase = orbital_phase_summary(age_f, 11.8622);
    let node_phase = orbital_phase_summary(age_f, 18.613);
    let prog_moon_phase = orbital_phase_summary(age_f, 27.32166);
    let uranus_arc = orbital_phase_summary(age_f, 84.02);
    let neptune_arc = orbital_phase_summary(age_f, 164.79);

    let joy_note = prof
        .joy
        .map(|j| format!(" Traditionally holds the Planetary Joy of {j}."))
        .unwrap_or_default();

    let astronomy = format!(
        "At completed age {age} ({} Solar Year of Life), Earth has completed {age} tropical revolutions (~{:.1} days elapsed). Major heliocentric/geocentric cycles stand at: Saturn {saturn_phase}, Jupiter {jupiter_phase}, Lunar Nodes {node_phase}, Secondary Progressed Moon {prog_moon_phase}, Uranus {uranus_arc}, and Neptune {neptune_arc}.\n\nActive Recurring Transits (Age {age}–{}):\n{active_summary_list}",
        ordinal_en(age + 1),
        age_f * 365.2422,
        age + 1,
    );

    let bonatti_note = if (age % 75) >= 39 && day_fird.cycle == night_fird.cycle {
        format!(
            " (Bonatti nocturnal order places {} in {}).",
            bonatti_night.short_label,
            ordinal_en(age + 1)
        )
    } else {
        String::new()
    };

    let astrology = format!(
        "Annual Profection: Completes age {age} into the {} House — {} ({}).{} Focus areas: {}. Identify whichever zodiac sign occupies your natal {} Whole-Sign House: its traditional ruler serves as Lord of the Year, highlighting any natal planets seated in the {} House and monthly profections advancing one sign every ~30.4 days.\n\nFirdaria Chronokrator (Cycle #{}):\n• Diurnal (Day Birth): {}\n• Nocturnal (Night Birth): {}{}",
        prof.ordinal,
        prof.greek_name,
        prof.angularity,
        joy_note,
        prof.topics,
        prof.ordinal,
        prof.ordinal,
        day_fird.cycle,
        day_fird.detail_label,
        night_fird.detail_label,
        bonatti_note,
    );

    let preparation_notes = format!(
        "1. Open your natal chart (whole-sign houses recommended) and locate the {} House and its domicile ruler (Lord of the Year).\n2. Confirm birth sect (Sun above horizon = Day / below horizon = Night): trace transits and natal aspects involving the active Firdaria Lord(s) — Day: {}, Night: {}.\n3. Pull the Solar Return chart for Birthday #{age} and mark active recurring transits listed above.",
        prof.ordinal, day_fird.short_label, night_fird.short_label,
    );
    let hard_badges: Vec<&str> = hits
        .iter()
        .map(|h| h.badge.as_str())
        .filter(|b| {
            *b == "Saturn Return"
                || (["Saturn ", "Uranus ", "Neptune ", "Pluto "].iter().any(|p| b.starts_with(p))
                    && (b.ends_with("Square") || b.ends_with("Opp.")))
        })
        .collect();
    let mut preparation_notes = preparation_notes;
    if !hard_badges.is_empty() {
        preparation_notes.push_str(&format!(
            "\n4. This year includes {}, traditionally demanding cycles. They are time-limited and tend to reward honest review, realistic commitments and steady effort (see kb://transits/challenging-periods).",
            hard_badges.join(", ")
        ));
    }

    let active_compact = hits
        .iter()
        .map(|h| h.badge.as_str())
        .take(5)
        .collect::<Vec<_>>()
        .join(", ");

    let science_facts = vec![
        ScienceFact {
            label: "Annual Profection".to_string(),
            value: format!(
                "{} House (Cycle #{prof_cycle}, {})",
                prof.ordinal, prof.angularity
            ),
        },
        ScienceFact {
            label: "Day Chart Firdaria".to_string(),
            value: format!("{} (Cycle #{})", day_fird.detail_label, day_fird.cycle),
        },
        ScienceFact {
            label: "Night Chart Firdaria".to_string(),
            value: format!("{} (Cycle #{})", night_fird.detail_label, night_fird.cycle),
        },
        ScienceFact {
            label: "Active Major Transits".to_string(),
            value: active_compact,
        },
        ScienceFact {
            label: "Saturn Orbital Phase".to_string(),
            value: saturn_phase.clone(),
        },
        ScienceFact {
            label: "Jupiter Orbital Phase".to_string(),
            value: jupiter_phase.clone(),
        },
        ScienceFact {
            label: "Lunar Nodal Phase".to_string(),
            value: node_phase.clone(),
        },
        ScienceFact {
            label: "Progressed Moon Phase".to_string(),
            value: prog_moon_phase.clone(),
        },
        ScienceFact {
            label: "Uranus / Neptune Arc".to_string(),
            value: format!("♅ {uranus_arc} • ♆ {neptune_arc}"),
        },
    ];

    let major_text_summary = hits
        .iter()
        .map(|h| h.headline.as_str())
        .collect::<Vec<_>>()
        .join("; ");

    let age_key = format!("age_{age}");
    let factoids = vec![
        bf(
            "hellenistic",
            &format!("{age_key}_prof"),
            &format!("{} House Annual Profection", prof.ordinal),
            &format!(
                "{} — {} (Cycle #{prof_cycle}).{} Topics: {}.",
                prof.greek_name, prof.angularity, joy_note, prof.topics
            ),
        ),
        bf(
            "medieval",
            &format!("{age_key}_fird"),
            &format!(
                "Firdaria (Day: {} | Night: {})",
                day_fird.short_label, night_fird.short_label
            ),
            &format!(
                "Diurnal: {}. Nocturnal (Abu Ma'shar / Al-Biruni): {}.{}",
                day_fird.detail_label,
                night_fird.detail_label,
                if (age % 75) >= 39 {
                    format!(
                        " Bonatti nocturnal variant: {}.",
                        bonatti_night.detail_label
                    )
                } else {
                    String::new()
                }
            ),
        ),
        bf(
            "modern",
            &format!("{age_key}_transits"),
            &format!("Recurring Age {age} Transits & Progressions"),
            &major_text_summary,
        ),
        bf(
            "vedic",
            &format!("{age_key}_jyotish"),
            &format!(
                "Tajika Varshaphala Muntha ({} Bhava) & Shani/Guru Cycles",
                prof.ordinal
            ),
            &format!(
                "In Tajika Varshaphala annual horoscopy, the natal Muntha advances to the {} House from natal Lagna ({} of 120-yr Paramayus Vimshottari span).",
                prof.ordinal,
                ordinal_en(age + 1)
            ),
        ),
        bf(
            "astronomy",
            &format!("{age_key}_astro"),
            &format!("Orbital Mechanics at {age} Tropical Years"),
            &format!(
                "Saturn: {saturn_phase} | Jupiter: {jupiter_phase} | Lunar Nodes: {node_phase} | Uranus: {uranus_arc}."
            ),
        ),
    ];

    let mut keywords = vec![
        format!("Age {age}"),
        format!("{age} years old"),
        format!("Year {}", age + 1),
        format!("{} House Profection", prof.ordinal),
        "Profection".to_string(),
        "Firdaria".to_string(),
        day_fird.major.to_string(),
        night_fird.major.to_string(),
    ];
    for h in &hits {
        if !keywords.contains(&h.badge) {
            keywords.push(h.badge.clone());
        }
    }

    let mut related_slugs: Vec<String> = Vec::new();
    if age > 0 {
        related_slugs.push(format!("kb://years/age-{}", age - 1));
    }
    if age < MAX_YEAR_OF_LIFE_AGE {
        related_slugs.push(format!("kb://years/age-{}", age + 1));
    }
    for base in [
        "kb://traditions/annual-profections",
        "kb://traditions/firdaria-time-lords",
        "kb://traditions/sect-hairesis",
    ] {
        related_slugs.push(base.to_string());
    }
    for h in &hits {
        if let Some(s) = h.related_slug {
            let s_str = s.to_string();
            if !related_slugs.contains(&s_str) {
                related_slugs.push(s_str);
            }
        }
    }

    let slug = format!("kb://years/age-{age}");
    KnowledgeArticle {
        expansion: None,
        slug: slug.clone(),
        category: "years_of_life".to_string(),
        title: format!(
            "Age {age} — {} House Profection ({} Year of Life)",
            prof.ordinal,
            ordinal_en(age + 1)
        ),
        subtitle,
        symbol: format!("{age}"),
        astronomy,
        astrology,
        preparation_notes,
        keywords,
        related_slugs,
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts,
        sources: vec![
            "Vettius Valens — Anthologies (Annual Profections, House = Age mod 12 + 1)".to_string(),
            "Abu Ma'shar / Al-Biruni — Kitab al-Tafhim (75-Year Firdaria)".to_string(),
            "JPL Planetary Mean Orbital Periods (DE441 Reference Constants)".to_string(),
        ],
        deep_link_uri: make_knowledge_deep_link(&slug),
        traditions: vec![
            "hellenistic".to_string(),
            "medieval".to_string(),
            "modern".to_string(),
            "vedic".to_string(),
            "astronomy".to_string(),
        ],
        user_tags: Vec::new(),
        factoids,
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

static YEAR_OF_LIFE_ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

pub fn year_of_life_articles() -> &'static [KnowledgeArticle] {
    YEAR_OF_LIFE_ARTICLES.get_or_init(|| {
        (0..=MAX_YEAR_OF_LIFE_AGE)
            .map(build_year_of_life_article)
            .collect()
    })
}

pub(crate) fn get_year_of_life_article_in_root(
    vault_root: &Path,
    age: u32,
) -> Option<KnowledgeArticle> {
    let base = year_of_life_articles().get(age as usize)?.clone();
    let store = load_user_knowledge_store_in_root(vault_root);
    Some(attach_user_factoids_to_builtin(
        base,
        &store.factoid_additions,
    ))
}

pub fn get_year_of_life_article(age: u32) -> Option<KnowledgeArticle> {
    get_year_of_life_article_in_root(&resolve_vault_root_dir(), age)
}

// ── SABIAN SYMBOLS ENCYCLOPEDIA (360° ECLIPTIC DEGREES) ────────────────────────

fn build_sabian_article(sym: crate::sabian::SabianSymbol) -> KnowledgeArticle {
    let prev_idx = if sym.index == 1 { 360 } else { sym.index - 1 };
    let next_idx = if sym.index == 360 { 1 } else { sym.index + 1 };
    let prev_slug = crate::sabian::sabian_by_index(prev_idx)
        .map(|s| s.slug)
        .unwrap_or_else(|| "kb://sabian/pisces-30".to_string());
    let next_slug = crate::sabian::sabian_by_index(next_idx)
        .map(|s| s.slug)
        .unwrap_or_else(|| "kb://sabian/aries-1".to_string());

    let span_text = format!(
        "{}°00′–{}°59′59″ {} (Absolute ecliptic longitude {:.0}°–{:.0}°, Degree {}/360 in {})",
        sym.degree - 1,
        sym.degree - 1,
        sym.sign,
        sym.lon_start_deg,
        sym.lon_end_deg,
        sym.index,
        sym.quarter,
    );

    let astronomy = format!(
        "Symbolic Vignette: “{}” (Keynote: {}).\n\nEcliptic Span: {}. Falls inside {} Decan {} ({} Face), Sequence #{} of 72 (5-fold step {}/5: {}).",
        sym.image_title,
        sym.keyword,
        span_text,
        sym.sign,
        sym.decan,
        sym.chaldean_face_ruler,
        sym.sequence_number,
        sym.five_fold_step,
        sym.five_fold_phase,
    );

    let astrology = format!(
        "{}\n\nBalanced Expression: {}.\n\nShadow / Overextension: {}.\n\n180° Opposition Polarity: {} — “{}”. Studying the degree alongside its opposite axis clarifies how {} effort matures inside {} ({}).",
        sym.interpretation,
        sym.constructive,
        sym.shadow,
        sym.polarity_label,
        sym.polarity_image_title,
        sym.label,
        sym.polarity_label,
        sym.hemicycle,
    );

    let preparation_notes = format!(
        "1. Degree Rounding Check: Any chart body or angle in {0}°00′–{0}°59′59″ {1} activates {2} (#{3}/360).\n2. Compare Direct Polarity Axis: Cross-read {2} alongside {4} to evaluate self-expression versus relational reciprocity.\n3. Five-Fold Rhythm: Positioned at Step {5}/5 ({6}) within Scene {7}/24 and {1} Decan {8} ({9}).",
        sym.degree - 1,
        sym.sign,
        sym.label,
        sym.index,
        sym.polarity_label,
        sym.five_fold_step,
        sym.five_fold_phase,
        sym.scene_number,
        sym.decan,
        sym.chaldean_face_ruler,
    );

    let science_facts = vec![
        ScienceFact {
            label: "Ecliptic Span".to_string(),
            value: format!(
                "{}°00′–{}°59′59″ {} ({:.0}°–{:.0}° abs)",
                sym.degree - 1,
                sym.degree - 1,
                sym.sign,
                sym.lon_start_deg,
                sym.lon_end_deg
            ),
        },
        ScienceFact {
            label: "Degree Index".to_string(),
            value: format!("{} / 360", sym.index),
        },
        ScienceFact {
            label: "Opposite Polarity".to_string(),
            value: sym.polarity_label.clone(),
        },
        ScienceFact {
            label: "Hemicycle".to_string(),
            value: sym.hemicycle.clone(),
        },
        ScienceFact {
            label: "Quarter".to_string(),
            value: sym.quarter.clone(),
        },
        ScienceFact {
            label: "Five-Fold Phase".to_string(),
            value: format!(
                "Seq {}/72 • Step {}/5 ({})",
                sym.sequence_number, sym.five_fold_step, sym.five_fold_phase
            ),
        },
        ScienceFact {
            label: "Decan & Face Ruler".to_string(),
            value: format!("Decan {} ({})", sym.decan, sym.chaldean_face_ruler),
        },
    ];

    let sab_key = format!("sabian_{}_{}", sym.sign_slug, sym.degree);
    let factoids = vec![
        bf(
            "modern",
            &format!("{sab_key}_keynote"),
            &format!("{} • {}", sym.keyword, sym.polarity_label),
            &format!(
                "“{}” — pairs across 180° with {} (“{}”). {}",
                sym.image_title, sym.polarity_label, sym.polarity_image_title, sym.interpretation,
            ),
        ),
        bf(
            "modern",
            &format!("{sab_key}_polarity"),
            "Constructive vs. Shadow Expression",
            &format!(
                "Integrated: {}. Overextended: {}. Five-fold phase {}/5 ({}).",
                sym.constructive, sym.shadow, sym.five_fold_step, sym.five_fold_phase
            ),
        ),
        bf(
            "astronomy",
            &format!("{sab_key}_span"),
            &format!("{} Ecliptic Sector & Chaldean Face", sym.label),
            &format!(
                "{}. Lies inside {} Decan {} (Chaldean face ruler: {}), Scene {}/24.",
                span_text, sym.sign, sym.decan, sym.chaldean_face_ruler, sym.scene_number
            ),
        ),
    ];

    let keywords = vec![
        "Sabian Symbol".to_string(),
        sym.sign.clone(),
        sym.label.clone(),
        sym.keyword.clone(),
        sym.polarity_label.clone(),
        sym.five_fold_phase.clone(),
        format!("{} Decan", sym.chaldean_face_ruler),
    ];

    KnowledgeArticle {
        expansion: None,
        slug: sym.slug.clone(),
        category: "sabian_symbols".to_string(),
        title: format!("{} — {}", sym.label, sym.image_title),
        subtitle: format!(
            "{} • Polarity: {} • Decan {} ({})",
            sym.keyword, sym.polarity_label, sym.decan, sym.chaldean_face_ruler
        ),
        symbol: format!("{}°{}", sym.degree, sym.sign_glyph),
        astronomy,
        astrology,
        preparation_notes,
        keywords,
        related_slugs: vec![
            prev_slug,
            next_slug,
            sym.polarity_slug.clone(),
            "kb://traditions/sabian-symbols".to_string(),
            "kb://traditions/decans-faces".to_string(),
        ],
        preset_query_key: None,
        image_asset: Some(sym.image_asset.clone()),
        nasa_id: Some(format!("PD-1824 • Urania's Mirror ({})", sym.sign)),
        nasa_credit: Some(sym.image_credit.clone()),
        nasa_url: Some(sym.image_source_url.clone()),
        science_facts,
        sources: vec![
            "1925 San Diego Sabian Taxonomy (Jones & Wheeler) — Original PARABOLA Synthesis"
                .to_string(),
            "1973 Cyclic Five-Fold Framing (Rudhyar)".to_string(),
            sym.image_credit,
        ],
        deep_link_uri: make_knowledge_deep_link(&sym.slug),
        traditions: vec!["modern".to_string(), "astronomy".to_string()],
        user_tags: Vec::new(),
        factoids,
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

static SABIAN_ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

pub fn sabian_symbol_articles() -> &'static [KnowledgeArticle] {
    SABIAN_ARTICLES.get_or_init(|| {
        crate::sabian::all_sabian_symbols()
            .into_iter()
            .map(build_sabian_article)
            .collect()
    })
}

fn user_knowledge_path_in_root(vault_root: &Path) -> PathBuf {
    vault_root.join(KB_USER_STORE_FILENAME)
}

pub(crate) fn load_user_knowledge_store_in_root(vault_root: &Path) -> UserKnowledgeStore {
    let path = user_knowledge_path_in_root(vault_root);
    let Ok(bytes) = crate::vault_crypto::read_vault_file_bytes(vault_root, &path) else {
        return UserKnowledgeStore::default();
    };
    let Ok(raw) = String::from_utf8(bytes) else {
        return UserKnowledgeStore::default();
    };
    serde_json::from_str::<UserKnowledgeStore>(&raw).unwrap_or_default()
}

pub(crate) fn save_user_knowledge_store_in_root(
    vault_root: &Path,
    store: &UserKnowledgeStore,
) -> Result<(), String> {
    fs::create_dir_all(vault_root).map_err(|e| format!("Failed creating vault directory: {e}"))?;
    let json = serde_json::to_string_pretty(store)
        .map_err(|e| format!("Failed serializing user knowledgebase: {e}"))?;
    crate::vault_crypto::write_vault_file_bytes(
        vault_root,
        &user_knowledge_path_in_root(vault_root),
        json.as_bytes(),
    )
    .map_err(|e| format!("Failed writing user knowledgebase: {e}"))
}

fn stored_user_article_to_public(
    u: &StoredUserArticle,
    attached: &[StoredAttachedFactoid],
) -> KnowledgeArticle {
    let mut traditions = clean_list(&u.traditions, true);
    if traditions.is_empty() {
        traditions.push("personal".to_string());
    }
    let mut factoids = u.factoids.clone();
    for att in attached {
        if att.target_slug.eq_ignore_ascii_case(&u.slug) {
            if !traditions
                .iter()
                .any(|t| t.eq_ignore_ascii_case(&att.factoid.tradition))
            {
                traditions.push(normalize_tradition_id(&att.factoid.tradition));
            }
            if !factoids.iter().any(|f| f.id == att.factoid.id) {
                factoids.push(att.factoid.clone());
            }
        }
    }
    for f in &factoids {
        let norm_t = normalize_tradition_id(&f.tradition);
        if !norm_t.is_empty() && !traditions.contains(&norm_t) {
            traditions.push(norm_t);
        }
    }
    KnowledgeArticle {
        expansion: None,
        slug: u.slug.clone(),
        category: if u.category.trim().is_empty() {
            "user_notes".to_string()
        } else {
            u.category.trim().to_ascii_lowercase()
        },
        title: u.title.clone(),
        subtitle: u.subtitle.clone(),
        symbol: if u.symbol.trim().is_empty() {
            "✎".to_string()
        } else {
            u.symbol.clone()
        },
        astronomy: u.body.clone(),
        astrology: String::new(),
        preparation_notes: u.notes.clone(),
        keywords: u.tags.clone(),
        related_slugs: u.related_slugs.clone(),
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: Vec::new(),
        sources: vec!["User-Contributed PARABOLA Vault Entry".to_string()],
        deep_link_uri: make_knowledge_deep_link(&u.slug),
        traditions,
        user_tags: u.tags.clone(),
        factoids,
        is_user_contributed: true,
        created_utc: Some(u.created_utc.clone()),
        updated_utc: Some(u.updated_utc.clone()),
    }
}

fn attach_user_factoids_to_builtin(
    mut article: KnowledgeArticle,
    attached: &[StoredAttachedFactoid],
) -> KnowledgeArticle {
    for att in attached {
        if att.target_slug.eq_ignore_ascii_case(&article.slug) {
            let norm_t = normalize_tradition_id(&att.factoid.tradition);
            if !norm_t.is_empty() && !article.traditions.contains(&norm_t) {
                article.traditions.push(norm_t);
            }
            for tag in &att.factoid.tags {
                if !tag.trim().is_empty() && !article.user_tags.contains(tag) {
                    article.user_tags.push(tag.clone());
                }
            }
            article.factoids.push(att.factoid.clone());
        }
    }
    article
}

fn slugify_kb_tail(title: &str) -> String {
    let mut out = String::new();
    let mut prev_dash = false;
    for ch in title.chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
            prev_dash = false;
        } else if !prev_dash && !out.is_empty() {
            out.push('-');
            prev_dash = true;
        }
    }
    let clean = out.trim_matches('-').chars().take(48).collect::<String>();
    if clean.is_empty() {
        format!("entry-{}", Utc::now().timestamp())
    } else {
        clean
    }
}

pub(crate) fn upsert_user_knowledge_article_in_root(
    vault_root: &Path,
    input: UserKnowledgeArticleInput,
) -> Result<KnowledgeArticle, String> {
    let title = input.title.trim().to_string();
    let body = input.body.trim().to_string();
    if title.is_empty() {
        return Err("Knowledge entry title cannot be empty".to_string());
    }
    if body.is_empty() {
        return Err("Knowledge entry body/notes cannot be empty".to_string());
    }

    let mut store = load_user_knowledge_store_in_root(vault_root);
    let now_utc = Utc::now().to_rfc3339();
    let requested_slug = input
        .slug
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(normalize_knowledge_slug);

    let canonical_slug = match requested_slug {
        Some(s) => {
            if ARTICLES.iter().any(|b| b.slug.eq_ignore_ascii_case(&s))
                || is_builtin_year_of_life_slug(&s)
            {
                return Err(format!(
                    "Cannot overwrite built-in article '{s}'; attach a factoid or use a custom title instead"
                ));
            }
            if !s.starts_with("kb://user/") {
                let tail = s.strip_prefix("kb://").unwrap_or(&s);
                format!("kb://user/{}", slugify_kb_tail(tail))
            } else {
                s
            }
        }
        None => {
            let base_tail = slugify_kb_tail(&title);
            let mut candidate = format!("kb://user/{base_tail}");
            let mut n = 2usize;
            while store
                .articles
                .iter()
                .any(|a| a.slug.eq_ignore_ascii_case(&candidate))
            {
                candidate = format!("kb://user/{base_tail}-{n}");
                n += 1;
            }
            candidate
        }
    };

    let cat_raw = input.category.trim().to_ascii_lowercase();
    let category = match cat_raw.as_str() {
        "bodies" | "astronomy" | "transits" | "aspects" | "lunations" | "cycles" | "traditions"
        | "years_of_life" | "sabian_symbols" | "signs" | "decans" | "nakshatras" | "houses"
        | "user_notes" => cat_raw,
        _ => "user_notes".to_string(),
    };

    let mut traditions = clean_list(&input.traditions, true);
    if traditions.is_empty() {
        traditions.push("personal".to_string());
    }
    let tags = clean_list(&input.tags, false);
    let existing = store
        .articles
        .iter()
        .find(|a| a.slug.eq_ignore_ascii_case(&canonical_slug))
        .cloned();

    let mut related_slugs: Vec<String> = input
        .related_slugs
        .iter()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .map(normalize_knowledge_slug)
        .collect();
    if related_slugs.is_empty()
        && let Some(ref ex) = existing
    {
        related_slugs = ex.related_slugs.clone();
    }

    let mut factoids: Vec<TraditionFactoid> = input
        .factoids
        .into_iter()
        .filter(|f| !f.text.trim().is_empty())
        .enumerate()
        .map(|(idx, f)| {
            let trad = {
                let n = normalize_tradition_id(&f.tradition);
                if n.is_empty() {
                    "personal".to_string()
                } else {
                    n
                }
            };
            TraditionFactoid {
                id: f.id.filter(|s| !s.trim().is_empty()).unwrap_or_else(|| {
                    format!("uf_{}_{idx}", Utc::now().timestamp_nanos_opt().unwrap_or(0))
                }),
                tradition: trad,
                term: f.term.trim().to_string(),
                text: f.text.trim().to_string(),
                tags: clean_list(&f.tags, false),
                is_user_contributed: true,
                created_utc: Some(now_utc.clone()),
                updated_utc: Some(now_utc.clone()),
            }
        })
        .collect();
    if factoids.is_empty()
        && let Some(ref ex) = existing
    {
        factoids = ex.factoids.clone();
    }

    let created_utc = existing
        .map(|a| a.created_utc)
        .unwrap_or_else(|| now_utc.clone());

    let stored = StoredUserArticle {
        slug: canonical_slug.clone(),
        category,
        title,
        subtitle: input.subtitle.trim().to_string(),
        symbol: if input.symbol.trim().is_empty() {
            "✎".to_string()
        } else {
            input.symbol.trim().to_string()
        },
        body,
        notes: input.notes.trim().to_string(),
        traditions,
        tags,
        related_slugs,
        factoids,
        created_utc,
        updated_utc: now_utc,
    };

    if let Some(slot) = store
        .articles
        .iter_mut()
        .find(|a| a.slug.eq_ignore_ascii_case(&canonical_slug))
    {
        *slot = stored.clone();
    } else {
        store.articles.push(stored.clone());
    }

    save_user_knowledge_store_in_root(vault_root, &store)?;
    Ok(stored_user_article_to_public(
        &stored,
        &store.factoid_additions,
    ))
}

pub fn upsert_user_knowledge_article(
    input: UserKnowledgeArticleInput,
) -> Result<KnowledgeArticle, String> {
    upsert_user_knowledge_article_in_root(&resolve_vault_root_dir(), input)
}

pub(crate) fn delete_user_knowledge_article_in_root(
    vault_root: &Path,
    slug_or_uri: &str,
) -> Result<bool, String> {
    let canonical = normalize_knowledge_slug(slug_or_uri);
    if ARTICLES
        .iter()
        .any(|b| b.slug.eq_ignore_ascii_case(&canonical))
        || is_builtin_year_of_life_slug(&canonical)
        || parse_sabian_slug_index(&canonical).is_some()
        || crate::knowledge_zodiac::is_builtin_zodiac_kb_slug(&canonical)
    {
        return Err(format!("Cannot delete built-in article '{canonical}'"));
    }
    let mut store = load_user_knowledge_store_in_root(vault_root);
    let before = store.articles.len();
    store
        .articles
        .retain(|a| !a.slug.eq_ignore_ascii_case(&canonical));
    if store.articles.len() == before {
        return Ok(false);
    }
    store
        .factoid_additions
        .retain(|f| !f.target_slug.eq_ignore_ascii_case(&canonical));
    save_user_knowledge_store_in_root(vault_root, &store)?;
    Ok(true)
}

pub fn delete_user_knowledge_article(slug_or_uri: &str) -> Result<bool, String> {
    delete_user_knowledge_article_in_root(&resolve_vault_root_dir(), slug_or_uri)
}

pub(crate) fn add_knowledge_factoid_in_root(
    vault_root: &Path,
    target_slug_or_uri: &str,
    input: KnowledgeFactoidInput,
) -> Result<KnowledgeArticle, String> {
    let text = input.text.trim().to_string();
    if text.is_empty() {
        return Err("Factoid text cannot be empty".to_string());
    }
    let existing = get_knowledge_article_in_root(vault_root, target_slug_or_uri)
        .ok_or_else(|| format!("Knowledgebase article '{target_slug_or_uri}' not found"))?;
    let target_slug = existing.slug.clone();
    let trad = {
        let norm = normalize_tradition_id(&input.tradition);
        if norm.is_empty() {
            "personal".to_string()
        } else {
            norm
        }
    };
    let now_utc = Utc::now().to_rfc3339();
    let fid = input
        .id
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("uf_{}", Utc::now().timestamp_nanos_opt().unwrap_or(0)));
    let factoid = TraditionFactoid {
        id: fid.clone(),
        tradition: trad.clone(),
        term: input.term.trim().to_string(),
        text,
        tags: clean_list(&input.tags, false),
        is_user_contributed: true,
        created_utc: Some(now_utc.clone()),
        updated_utc: Some(now_utc),
    };

    let mut store = load_user_knowledge_store_in_root(vault_root);
    if let Some(user_art) = store
        .articles
        .iter_mut()
        .find(|a| a.slug.eq_ignore_ascii_case(&target_slug))
    {
        if !user_art
            .traditions
            .iter()
            .any(|t| t.eq_ignore_ascii_case(&trad))
        {
            user_art.traditions.push(trad);
        }
        if let Some(slot) = user_art.factoids.iter_mut().find(|f| f.id == fid) {
            *slot = factoid;
        } else {
            user_art.factoids.push(factoid);
        }
    } else if let Some(slot) = store
        .factoid_additions
        .iter_mut()
        .find(|f| f.target_slug.eq_ignore_ascii_case(&target_slug) && f.factoid.id == fid)
    {
        slot.factoid = factoid;
    } else {
        store.factoid_additions.push(StoredAttachedFactoid {
            target_slug: target_slug.clone(),
            factoid,
        });
    }

    save_user_knowledge_store_in_root(vault_root, &store)?;
    get_knowledge_article_in_root(vault_root, &target_slug)
        .ok_or_else(|| "Failed reloading updated article".to_string())
}

pub fn add_knowledge_factoid(
    target_slug_or_uri: &str,
    input: KnowledgeFactoidInput,
) -> Result<KnowledgeArticle, String> {
    add_knowledge_factoid_in_root(&resolve_vault_root_dir(), target_slug_or_uri, input)
}

pub(crate) fn delete_knowledge_factoid_in_root(
    vault_root: &Path,
    target_slug_or_uri: &str,
    factoid_id: &str,
) -> Result<KnowledgeArticle, String> {
    let canonical = normalize_knowledge_slug(target_slug_or_uri);
    let mut store = load_user_knowledge_store_in_root(vault_root);
    let mut removed = false;
    if let Some(user_art) = store
        .articles
        .iter_mut()
        .find(|a| a.slug.eq_ignore_ascii_case(&canonical))
    {
        let before = user_art.factoids.len();
        user_art.factoids.retain(|f| f.id != factoid_id);
        removed = user_art.factoids.len() < before;
    }
    let before_att = store.factoid_additions.len();
    store.factoid_additions.retain(|a| {
        !(a.target_slug.eq_ignore_ascii_case(&canonical) && a.factoid.id == factoid_id)
    });
    if store.factoid_additions.len() < before_att {
        removed = true;
    }
    if !removed {
        return Err(format!(
            "User-contributed factoid '{factoid_id}' not found on '{canonical}'"
        ));
    }
    save_user_knowledge_store_in_root(vault_root, &store)?;
    get_knowledge_article_in_root(vault_root, &canonical)
        .ok_or_else(|| format!("Article '{canonical}' not found"))
}

pub fn delete_knowledge_factoid(
    target_slug_or_uri: &str,
    factoid_id: &str,
) -> Result<KnowledgeArticle, String> {
    delete_knowledge_factoid_in_root(&resolve_vault_root_dir(), target_slug_or_uri, factoid_id)
}

fn all_merged_articles_in_root(vault_root: &Path) -> Vec<KnowledgeArticle> {
    let store = load_user_knowledge_store_in_root(vault_root);
    let years = year_of_life_articles();
    let sabians = sabian_symbol_articles();
    let signs = crate::knowledge_zodiac::sign_articles();
    let decans = crate::knowledge_zodiac::decan_articles();
    let naks = crate::knowledge_zodiac::nakshatra_articles();
    let houses = crate::knowledge_zodiac::house_articles();
    let mut out: Vec<KnowledgeArticle> = Vec::with_capacity(
        ARTICLES.len()
            + years.len()
            + sabians.len()
            + signs.len()
            + decans.len()
            + naks.len()
            + houses.len()
            + store.articles.len(),
    );
    for u in store.articles.iter().rev() {
        out.push(stored_user_article_to_public(u, &store.factoid_additions));
    }
    let adjacent = unlocked_adjacent_systems(vault_root);
    let adjacent_articles: Vec<KnowledgeArticle> =
        adjacent.iter().flat_map(|a| (a.articles)().iter().cloned()).collect();
    let builtins = ARTICLES
        .iter()
        .map(to_article)
        .chain(signs.iter().cloned())
        .chain(decans.iter().cloned())
        .chain(naks.iter().cloned())
        .chain(houses.iter().cloned())
        .chain(years.iter().cloned())
        .chain(sabians.iter().cloned())
        .chain(crate::knowledge_gemstones::articles().iter().cloned())
        .chain(crate::knowledge_stars::articles().iter().cloned())
        .chain(crate::knowledge_mansions::articles().iter().cloned())
        .chain(crate::kb_index::guide_articles().iter().cloned())
        .chain(adjacent_articles);
    for mut art in builtins {
        for a in &adjacent {
            art.factoids.extend((a.factoids_for)(&art.slug));
        }
        out.push(attach_user_factoids_to_builtin(
            art,
            &store.factoid_additions,
        ));
    }
    out
}

pub(crate) fn list_tradition_lenses_in_root(vault_root: &Path) -> Vec<TraditionLensInfo> {
    let articles = all_merged_articles_in_root(vault_root);
    let mut article_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut factoid_counts: BTreeMap<String, usize> = BTreeMap::new();
    let mut discovered_order: Vec<String> = Vec::new();

    let unlocked: Vec<&str> = unlocked_adjacent_systems(vault_root).iter().map(|a| a.id).collect();
    for def in BUILTIN_TRADITION_LENSES {
        if adjacent_system(def.id).is_none() || unlocked.contains(&def.id) {
            discovered_order.push(def.id.to_string());
        }
    }

    for art in &articles {
        let mut art_trads: BTreeSet<String> = BTreeSet::new();
        for t in &art.traditions {
            let norm = normalize_tradition_id(t);
            if !norm.is_empty() {
                art_trads.insert(norm.clone());
                if !discovered_order.contains(&norm) {
                    discovered_order.push(norm);
                }
            }
        }
        for f in &art.factoids {
            let norm = normalize_tradition_id(&f.tradition);
            if !norm.is_empty() {
                *factoid_counts.entry(norm.clone()).or_insert(0) += 1;
                art_trads.insert(norm.clone());
                if !discovered_order.contains(&norm) {
                    discovered_order.push(norm);
                }
            }
        }
        for t in art_trads {
            *article_counts.entry(t).or_insert(0) += 1;
        }
    }

    discovered_order
        .into_iter()
        .map(|id| {
            if let Some(def) = BUILTIN_TRADITION_LENSES.iter().find(|b| b.id == id) {
                TraditionLensInfo {
                    id: def.id.to_string(),
                    label: def.label.to_string(),
                    symbol: def.symbol.to_string(),
                    description: def.description.to_string(),
                    is_builtin: true,
                    article_count: *article_counts.get(def.id).unwrap_or(&0),
                    factoid_count: *factoid_counts.get(def.id).unwrap_or(&0),
                    kind: if adjacent_system(def.id).is_some() { "adjacent" } else { "astrological" }.to_string(),
                }
            } else {
                let mut chars = id.chars();
                let cap_label = match chars.next() {
                    Some(first) => format!("{}{}", first.to_uppercase(), chars.as_str()),
                    None => id.clone(),
                };
                TraditionLensInfo {
                    id: id.clone(),
                    label: cap_label,
                    symbol: "◈".to_string(),
                    description: "Custom user-contributed tradition lens.".to_string(),
                    is_builtin: false,
                    article_count: *article_counts.get(&id).unwrap_or(&0),
                    factoid_count: *factoid_counts.get(&id).unwrap_or(&0),
                    kind: default_lens_kind(),
                }
            }
        })
        .collect()
}


pub fn list_tradition_lenses() -> Vec<TraditionLensInfo> {
    list_tradition_lenses_in_root(&resolve_vault_root_dir())
}

pub(crate) fn list_knowledge_articles_filtered_in_root(
    vault_root: &Path,
    category: Option<&str>,
    search: Option<&str>,
    lenses: Option<&[String]>,
    tag: Option<&str>,
    include_user: bool,
) -> Vec<KnowledgeArticle> {
    let cat_filter = category
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty() && s != "all");
    let query = search
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty());
    let tag_filter = tag
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty());
    let lens_set: Option<BTreeSet<String>> = lenses.map(|arr| {
        arr.iter()
            .map(|s| normalize_tradition_id(s))
            .filter(|s| !s.is_empty())
            .collect()
    });

    all_merged_articles_in_root(vault_root)
        .into_iter()
        .filter(|a| {
            if !include_user && a.is_user_contributed {
                return false;
            }
            if let Some(ref c) = cat_filter
                && a.category != *c
            {
                return false;
            }
            if let Some(ref active_lenses) = lens_set {
                if active_lenses.is_empty() {
                    return false;
                }
                let matches_trad = a
                    .traditions
                    .iter()
                    .any(|t| active_lenses.contains(&normalize_tradition_id(t)));
                let matches_fact = a
                    .factoids
                    .iter()
                    .any(|f| active_lenses.contains(&normalize_tradition_id(&f.tradition)));
                if !matches_trad && !matches_fact {
                    return false;
                }
            }
            if let Some(ref tg) = tag_filter {
                let tag_hit = a.user_tags.iter().any(|t| t.eq_ignore_ascii_case(tg))
                    || a.keywords.iter().any(|k| k.eq_ignore_ascii_case(tg))
                    || a.factoids
                        .iter()
                        .any(|f| f.tags.iter().any(|t| t.eq_ignore_ascii_case(tg)));
                if !tag_hit {
                    return false;
                }
            }
            if let Some(ref q) = query {
                let fact_hay: Vec<String> = a
                    .factoids
                    .iter()
                    .map(|f| format!("{} {} {}", f.tradition, f.term, f.text))
                    .collect();
                let hay = format!(
                    "{} {} {} {} {} {} {} {} {}",
                    a.slug,
                    a.title,
                    a.subtitle,
                    a.astronomy,
                    a.astrology,
                    a.keywords.join(" "),
                    a.user_tags.join(" "),
                    a.traditions.join(" "),
                    fact_hay.join(" ")
                )
                .to_ascii_lowercase();
                return hay.contains(q);
            }
            true
        })
        .collect()
}

pub fn list_knowledge_articles_filtered(
    category: Option<&str>,
    search: Option<&str>,
    lenses: Option<&[String]>,
    tag: Option<&str>,
    include_user: bool,
) -> Vec<KnowledgeArticle> {
    list_knowledge_articles_filtered_in_root(
        &resolve_vault_root_dir(),
        category,
        search,
        lenses,
        tag,
        include_user,
    )
}

pub fn list_knowledge_articles(
    category: Option<&str>,
    search: Option<&str>,
) -> Vec<KnowledgeArticle> {
    list_knowledge_articles_filtered(category, search, None, None, true)
}

fn resolve_builtin_by_canonical(canonical: &str) -> Option<KnowledgeArticle> {
    if let Some(found) = ARTICLES
        .iter()
        .find(|a| a.slug.eq_ignore_ascii_case(canonical))
    {
        return Some(to_article(found));
    }
    if let Some(age) = parse_year_of_life_age(canonical) {
        return year_of_life_articles().get(age as usize).cloned();
    }
    if let Some(sab_idx) = parse_sabian_slug_index(canonical) {
        return sabian_symbol_articles()
            .get((sab_idx - 1) as usize)
            .cloned();
    }
    if let Some(sign_idx) = crate::knowledge_zodiac::parse_sign_slug_index(canonical) {
        return crate::knowledge_zodiac::sign_articles()
            .get(sign_idx)
            .cloned();
    }
    if let Some(dec_idx) = crate::knowledge_zodiac::parse_decan_slug_index(canonical) {
        return crate::knowledge_zodiac::decan_articles()
            .get(dec_idx)
            .cloned();
    }
    if let Some(nak_idx) = crate::knowledge_zodiac::parse_nakshatra_slug_index(canonical) {
        return crate::knowledge_zodiac::nakshatra_articles()
            .get(nak_idx)
            .cloned();
    }
    if let Some(house_idx) = crate::knowledge_zodiac::parse_house_slug_index(canonical) {
        return crate::knowledge_zodiac::house_articles()
            .get(house_idx)
            .cloned();
    }
    if let Some(gem) = crate::knowledge_gemstones::get(canonical) {
        return Some(gem);
    }
    crate::knowledge_stars::get(canonical)
        .or_else(|| crate::knowledge_mansions::get(canonical))
        .or_else(|| crate::kb_index::guide_article(canonical))
}

pub(crate) fn get_knowledge_article_in_root(
    vault_root: &Path,
    slug_or_uri: &str,
) -> Option<KnowledgeArticle> {
    let canonical = normalize_knowledge_slug(slug_or_uri);
    let store = load_user_knowledge_store_in_root(vault_root);

    let lower = canonical.to_ascii_lowercase();
    if let Some(sys) = ADJACENT_SYSTEMS.iter().find(|a| lower.starts_with(a.slug_prefix)) {
        if !crate::ui_theme::is_experiment_unlocked_in_root(vault_root, sys.id) {
            return None;
        }
        return (sys.articles)()
            .iter()
            .find(|a| a.slug.eq_ignore_ascii_case(&canonical))
            .map(|a| attach_user_factoids_to_builtin(a.clone(), &store.factoid_additions));
    }
    if let Some(found_user) = store
        .articles
        .iter()
        .find(|a| a.slug.eq_ignore_ascii_case(&canonical))
    {
        return Some(stored_user_article_to_public(
            found_user,
            &store.factoid_additions,
        ));
    }
    if let Some(mut builtin) = resolve_builtin_by_canonical(&canonical) {
        for a in unlocked_adjacent_systems(vault_root) {
            builtin.factoids.extend((a.factoids_for)(&builtin.slug));
        }
        return Some(attach_user_factoids_to_builtin(
            builtin,
            &store.factoid_additions,
        ));
    }

    let tail = canonical
        .strip_prefix("kb://")
        .unwrap_or(&canonical)
        .to_ascii_lowercase();
    let tail_match = |slug: &str| {
        slug.strip_prefix("kb://")
            .map(|s| s.ends_with(&tail) || s.eq_ignore_ascii_case(&tail))
            .unwrap_or(false)
    };
    if let Some(found_user) = store.articles.iter().find(|a| tail_match(&a.slug)) {
        return Some(stored_user_article_to_public(
            found_user,
            &store.factoid_additions,
        ));
    }
    ARTICLES
        .iter()
        .find(|a| tail_match(a.slug))
        .map(|def| attach_user_factoids_to_builtin(to_article(def), &store.factoid_additions))
}

pub fn get_knowledge_article(slug_or_uri: &str) -> Option<KnowledgeArticle> {
    get_knowledge_article_in_root(&resolve_vault_root_dir(), slug_or_uri)
}

pub fn knowledge_link_for_slug(slug_or_uri: &str) -> Option<KnowledgeLink> {
    get_knowledge_article(slug_or_uri).map(|a| a.to_link())
}

pub fn knowledge_link_for_aspect(angle_deg: f64) -> KnowledgeLink {
    let candidates: &[(f64, &str)] = &[
        (0.0, "kb://aspects/conjunction"),
        (30.0, "kb://aspects/semisextile"),
        (45.0, "kb://aspects/semisquare"),
        (60.0, "kb://aspects/sextile"),
        (72.0, "kb://aspects/quintile"),
        (90.0, "kb://aspects/square"),
        (120.0, "kb://aspects/trine"),
        (135.0, "kb://aspects/sesquiquadrate"),
        (144.0, "kb://aspects/biquintile"),
        (150.0, "kb://aspects/quincunx"),
        (180.0, "kb://aspects/opposition"),
    ];
    let norm = angle_deg.abs().rem_euclid(360.0);
    let folded = if norm > 180.0 { 360.0 - norm } else { norm };
    let slug = candidates
        .iter()
        .find(|(a, _)| (folded - *a).abs() <= 1.2)
        .map(|(_, s)| *s)
        .unwrap_or("kb://aspects/custom-harmonic");
    knowledge_link_for_slug(slug).expect("aspect slug always exists in ARTICLES")
}

pub fn knowledge_link_for_moon_phase(octant_idx: u8) -> KnowledgeLink {
    let slug = match octant_idx % 8 {
        0 => "kb://lunations/new-moon",
        1 => "kb://lunations/waxing-crescent",
        2 => "kb://lunations/first-quarter",
        3 => "kb://lunations/waxing-gibbous",
        4 => "kb://lunations/full-moon",
        5 => "kb://lunations/waning-gibbous",
        6 => "kb://lunations/last-quarter",
        _ => "kb://lunations/waning-crescent",
    };
    knowledge_link_for_slug(slug).expect("moon phase slug always exists in ARTICLES")
}

// ── PUBLIC-DOMAIN CLASSICAL LIBRARY ──────────────────────────────────────────

struct BookDef {
    id: &'static str,
    title: &'static str,
    author: &'static str,
    era: &'static str,
    original_year: &'static str,
    edition_note: &'static str,
    license: &'static str,
    source_url: &'static str,
    asset_file: &'static str,
    bundled_locally: bool,
    tradition: &'static str,
    traditions: &'static [&'static str],
    summary: &'static str,
    approx_chars: usize,
}

const LIBRARY_BOOKS: &[BookDef] = &[
    BookDef {
        id: "ptolemy_tetrabiblos",
        title: "Tetrabiblos (Four Books on the Influence of the Stars)",
        author: "Claudius Ptolemy (tr. J. M. Ashmand)",
        era: "Hellenistic Alexandria / Regency Translation",
        original_year: "~150 CE (tr. 1822)",
        edition_note: "J. M. Ashmand 1822 translation (1900 reprint digitization); unedited historical source (EPUB 3).",
        license: "Public Domain (Expired Copyright, pre-1929)",
        source_url: "https://archive.org/details/ptolemystetrabib00ptol",
        asset_file: "ptolemy_tetrabiblos_ashmand_1822.epub",
        bundled_locally: true,
        tradition: "hellenistic",
        traditions: &["hellenistic", "astronomy"],
        summary: "Foundational four-book Hellenistic treatise connecting astronomical geometry, seasons, syzygies, eclipses, and natal methods.",
        approx_chars: 513_202,
    },
    BookDef {
        id: "lilly_christian_astrology",
        title: "An Introduction to Astrology (Lilly & Zadkiel 1852 Edition)",
        author: "William Lilly (ed. Zadkiel, 1852 Bohn Edition)",
        era: "17th-Century English / 1852 London Edition",
        original_year: "1647 / 1852",
        edition_note: "Unrestricted 1852 H. G. Bohn Public Domain digitization from Harvard Library / Internet Archive (`anintroductiont00zadkgoog`), derived from Lilly's 1647 Christian Astrology.",
        license: "Public Domain (Published 1852, pre-1929 PD)",
        source_url: "https://archive.org/details/anintroductiont00zadkgoog",
        asset_file: "lilly_introduction_astrology_1852.epub",
        bundled_locally: true,
        tradition: "medieval_renaissance",
        traditions: &["medieval", "hellenistic"],
        summary: "Classical English horary and natal manual detailing ephemeris usage, planetary tables, aspects, and traditional essential dignities.",
        approx_chars: 871_097,
    },
    BookDef {
        id: "bonatti_anima_astrologiae",
        title: "Anima Astrologiae (The Astrologer's Guide)",
        author: "Guido Bonatti & Jerome Cardan (tr. Henry Coley / ed. W. Lilly)",
        era: "Medieval Italian / 17th-c. English",
        original_year: "1676 (reprint 1886)",
        edition_note: "1886 London edition compiled by William Clarke Serjeant from Lilly's 1676 edition (EPUB 3).",
        license: "Public Domain (Published 1676 / 1886)",
        source_url: "https://archive.org/details/astrologersguide00lill",
        asset_file: "bonatti_lilly_anima_astrologiae_1676.epub",
        bundled_locally: true,
        tradition: "medieval_renaissance",
        traditions: &["medieval"],
        summary: "146 classical aphorisms from Guido Bonatti alongside Cardan's aphorisms—a historical window into medieval astronomical aphorism collections.",
        approx_chars: 306_629,
    },
    BookDef {
        id: "galileo_sidereus_nuncius",
        title: "Sidereus Nuncius (The Sidereal Messenger)",
        author: "Galileo Galilei (tr. Edward Stafford Carlos)",
        era: "Early Telescopic Astronomy (Padua)",
        original_year: "1610 (tr. 1880)",
        edition_note: "Project Gutenberg / Archive.org proofread English translation (Ebook #46036, EPUB 3).",
        license: "Public Domain (1610 / 1880)",
        source_url: "https://archive.org/details/thesiderealmesse46036gut",
        asset_file: "galileo_sidereus_nuncius_1610.epub",
        bundled_locally: true,
        tradition: "astronomy",
        traditions: &["astronomy"],
        summary: "Landmark astronomical report documenting lunar mountains, Milky Way star resolution, and the 1610 discovery of Jupiter's four Galilean moons.",
        approx_chars: 156_516,
    },
    BookDef {
        id: "sepharial_astrology_1920",
        title: "Astrology: How to Make and Read Your Own Horoscope",
        author: "Sepharial (Walter Gorn Old)",
        era: "Early 20th Century",
        original_year: "~1913",
        edition_note: "Project Gutenberg proofread plain text (Ebook #46963, EPUB 3).",
        license: "Public Domain (Pre-1929 US PD)",
        source_url: "https://archive.org/details/astrologyhowtoma46963gut",
        asset_file: "sepharial_astrology_1920.epub",
        bundled_locally: true,
        tradition: "modern",
        traditions: &["modern", "astronomy"],
        summary: "Clear turn-of-the-century manual walking through hand calculation from ephemerides, sidereal time, houses, and aspect orbs.",
        approx_chars: 203_659,
    },
    BookDef {
        id: "surya_siddhanta_1860",
        title: "Surya-Siddhanta: A Text-Book of Hindu Astronomy",
        author: "Rev. Ebenezer Burgess (Translator & Annotator)",
        era: "Classical Indian Astronomy / 1860 Translation",
        original_year: "c. 400 CE (tr. 1860)",
        edition_note: "Journal of the American Oriental Society Vol. 6 (1858–1860) digitized on Internet Archive (`jstor-592174` / `in.ernet.dli.2015.96668`, EPUB 3).",
        license: "Public Domain (Published 1860, pre-1929 PD)",
        source_url: "https://archive.org/details/in.ernet.dli.2015.96668",
        asset_file: "surya_siddhanta_burgess_1860.epub",
        bundled_locally: true,
        tradition: "jyotish_sidereal",
        traditions: &["vedic", "astronomy"],
        summary: "Foundational Sanskrit astronomical treatise with Rev. Burgess's mathematical commentary on mean/true planetary motions, epicycles, eclipses, Nakshatras, and sidereal ayanamsa.",
        approx_chars: 1_087_883,
    },
    BookDef {
        id: "varahamihira_brihat_jataka_1885",
        title: "The Brihat Jataka of Varaha Mihira",
        author: "Varahamihira (tr. N. Chidambaram Iyer)",
        era: "6th Century CE Classical Jyotish",
        original_year: "~550 CE (tr. 1885 / 1905)",
        edition_note: "N. Chidambaram Iyer's English translation of the foundational Jyotish natal treatise (Internet Archive `brihatjataka00varaiala`, EPUB 3).",
        license: "Public Domain (Published 1885 / 1905, pre-1929 PD)",
        source_url: "https://archive.org/details/brihatjataka00varaiala",
        asset_file: "varahamihira_brihat_jataka_1885.epub",
        bundled_locally: true,
        tradition: "jyotish_sidereal",
        traditions: &["vedic"],
        summary: "Classic 28-chapter Jyotish manual detailing rashi signs, graha strengths (Shadbala foundations), yogas, vargas, and ayurdaya calculations.",
        approx_chars: 463_415,
    },
    BookDef {
        id: "varahamihira_brihat_samhita_1884",
        title: "The Brihat Samhita of Varaha Mihira",
        author: "Varahamihira (tr. N. Chidambaram Iyer)",
        era: "6th Century CE Classical Jyotish & Astronomy",
        original_year: "~550 CE (tr. 1884)",
        edition_note: "N. Chidambaram Iyer 1884 Madura English translation covering Indian astronomy, eclipses, planetary courses, and mundane cycles (`bihatsahitvarah00iyergoog`, EPUB 3).",
        license: "Public Domain (Published 1884, pre-1929 PD)",
        source_url: "https://archive.org/details/bihatsahitvarah00iyergoog",
        asset_file: "varahamihira_brihat_samhita_1884.epub",
        bundled_locally: true,
        tradition: "jyotish_sidereal",
        traditions: &["vedic", "mundane", "astronomy"],
        summary: "Encyclopedic 6th-century treatise on mundane Jyotish, planetary synodic transits through Nakshatras, solar/lunar eclipses, and seasonal meteorology.",
        approx_chars: 822_058,
    },
    BookDef {
        id: "brennand_hindu_astronomy_1896",
        title: "Hindu Astronomy",
        author: "W. Brennand",
        era: "19th-Century Comparative Siddhanta Study",
        original_year: "1896",
        edition_note: "Chas. Straker & Sons (London, 1896) digitization from University of Toronto Library (`hinduastronomy00brenuoft`, EPUB 3).",
        license: "Public Domain (Published 1896, pre-1929 PD)",
        source_url: "https://archive.org/details/hinduastronomy00brenuoft",
        asset_file: "brennand_hindu_astronomy_1896.epub",
        bundled_locally: true,
        tradition: "jyotish_sidereal",
        traditions: &["vedic", "astronomy"],
        summary: "Detailed mathematical study comparing the Surya Siddhanta, Vedanga Jyotisha, Nakshatra coordinates, precession models, and planetary epochs.",
        approx_chars: 560_709,
    },
    BookDef {
        id: "allen_star_names_1899",
        title: "Star-Names and Their Meanings",
        author: "Richard Hinckley Allen",
        era: "Sidereal Fixed-Star & Nakshatra Catalog",
        original_year: "1899",
        edition_note: "G. E. Stechert (New York, 1899) public-domain reference (`starnamesandthe00allegoog`, EPUB 3).",
        license: "Public Domain (Published 1899, pre-1929 PD)",
        source_url: "https://archive.org/details/starnamesandthe00allegoog",
        asset_file: "allen_star_names_1899.epub",
        bundled_locally: true,
        tradition: "jyotish_sidereal",
        traditions: &["astronomy", "vedic", "hellenistic"],
        summary: "Classic comparative reference indexing fixed-star names, ecliptic positions, zodiacal constellations, Arabic manazil, and Vedic Nakshatra fiducials (Spica/Chitra, Regulus, Aldebaran).",
        approx_chars: 1_506_518,
    },
    BookDef {
        id: "newcomb_spherical_astronomy_1906",
        title: "A Compendium of Spherical Astronomy",
        author: "Simon Newcomb",
        era: "Modern Celestial Mechanics & Precession Reference",
        original_year: "1906",
        edition_note: "Macmillan Co. (New York, 1906) digitization (`compendiumofsphe00newcrich`, EPUB 3).",
        license: "Public Domain (Published 1906, pre-1929 PD)",
        source_url: "https://archive.org/details/compendiumofsphe00newcrich",
        asset_file: "newcomb_spherical_astronomy_1906.epub",
        bundled_locally: true,
        tradition: "astronomy",
        traditions: &["astronomy"],
        summary: "Foundational astrometric treatise deriving precession, nutation, obliquity of the ecliptic, sidereal time, and reduction of fixed-star catalogs.",
        approx_chars: 754_605,
    },
    BookDef {
        id: "valens_anthologies_ref",
        title: "Anthologies (Anthologiarum Libri IX) — Classical Catalog Reference",
        author: "Vettius Valens of Antioch",
        era: "2nd Century CE Hellenistic",
        original_year: "~150–175 CE (Kroll Greek 1908)",
        edition_note: "Wilhelm Kroll 1908 Public Domain Greek critical edition archived externally; Mark T. Riley's 2022 English print edition is copyrighted and excluded for strict license hygiene.",
        license: "External Reference Only (Kroll 1908 Greek Public Domain)",
        source_url: "https://archive.org/details/bub_gb_OQ_gAAAAMAAJ",
        asset_file: "",
        bundled_locally: false,
        tradition: "hellenistic",
        traditions: &["hellenistic"],
        summary: "2nd-century practitioner handbook of ~130 historical horoscopes, Zodiacal Releasing, lots, and Alexandrian solar/lunar tables.",
        approx_chars: 0,
    },
    BookDef {
        id: "bphs_parashara_ref",
        title: "Brihat Parashara Hora Shastra — Archival Catalog Reference",
        author: "attributed to Sage Parashara",
        era: "Classical Jyotish Compilation",
        original_year: "Classical Sanskrit Tradition",
        edition_note: "Links to public-domain Sanskrit/archival scans on Internet Archive; contemporary copyrighted English translations (e.g., Santhanam/Sharma) are omitted for strict license hygiene.",
        license: "External Reference Only (Modern Copyrighted Translations Omitted)",
        source_url: "https://archive.org/details/brihat-parashara-hora-sastra",
        asset_file: "",
        bundled_locally: false,
        tradition: "jyotish_sidereal",
        traditions: &["vedic"],
        summary: "Root treatise of Parashari Jyotish organizing Shodashvarga harmonic divisions, Vimshottari Dasha periods, Ashtakavarga bindus, and planetary yogas.",
        approx_chars: 0,
    },
];

impl BookDef {
    fn to_meta(&self) -> PublicDomainBookMeta {
        PublicDomainBookMeta {
            id: self.id.to_string(),
            title: self.title.to_string(),
            author: self.author.to_string(),
            era: self.era.to_string(),
            original_year: self.original_year.to_string(),
            edition_note: self.edition_note.to_string(),
            license: self.license.to_string(),
            source_url: self.source_url.to_string(),
            asset_file: self.asset_file.to_string(),
            bundled_locally: self.bundled_locally,
            tradition: self.tradition.to_string(),
            traditions: self.traditions.iter().map(|s| (*s).to_string()).collect(),
            summary: self.summary.to_string(),
            approx_chars: self.approx_chars,
        }
    }
}

pub fn list_library_books() -> Vec<PublicDomainBookMeta> {
    LIBRARY_BOOKS.iter().map(BookDef::to_meta).collect()
}

fn find_ebook_path(asset_file: &str) -> Option<PathBuf> {
    if asset_file.is_empty() {
        return None;
    }
    let mut roots: Vec<PathBuf> = Vec::new();
    if let Ok(custom) = std::env::var("PARABOLA_ASSETS_DIR") {
        roots.push(PathBuf::from(custom).join("ebooks"));
    }
    roots.push(std::env::temp_dir().join("parabola_library").join("cache"));
    if let Some(vault_root) = Some(resolve_vault_root_dir()) {
        roots.push(vault_root.join("ebooks_cache"));
    }
    if let Ok(cwd) = std::env::current_dir() {
        roots.push(cwd.join("flutter_ui/assets/ebooks"));
        roots.push(cwd.join("assets/ebooks"));
        roots.push(cwd.join("../flutter_ui/assets/ebooks"));
    }
    if let Ok(exe) = std::env::current_exe()
        && let Some(dir) = exe.parent()
    {
        roots.push(dir.join("data/flutter_assets/assets/ebooks"));
        roots.push(dir.join("assets/ebooks"));
    }
    roots.push(
        PathBuf::from(concat!(env!("CARGO_MANIFEST_DIR"), "/../.."))
            .join("flutter_ui/assets/ebooks"),
    );

    for root in roots {
        let p = root.join(asset_file);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

fn read_u16_le(bytes: &[u8], off: usize) -> Option<u16> {
    let slice: [u8; 2] = bytes.get(off..off + 2)?.try_into().ok()?;
    Some(u16::from_le_bytes(slice))
}

fn read_u32_le(bytes: &[u8], off: usize) -> Option<u32> {
    let slice: [u8; 4] = bytes.get(off..off + 4)?.try_into().ok()?;
    Some(u32::from_le_bytes(slice))
}

fn extract_epub_entries(zip_bytes: &[u8]) -> Result<BTreeMap<String, Vec<u8>>, String> {
    if zip_bytes.len() < 22 {
        return Err("EPUB ZIP archive is truncated".to_string());
    }
    let search_start = zip_bytes.len().saturating_sub(65_557);
    let mut eocd_pos: Option<usize> = None;
    for pos in (search_start..=zip_bytes.len() - 22).rev() {
        if zip_bytes[pos..pos + 4] == [0x50, 0x4b, 0x05, 0x06] {
            let comment_len = read_u16_le(zip_bytes, pos + 20).unwrap_or(u16::MAX) as usize;
            if pos + 22 + comment_len == zip_bytes.len() {
                eocd_pos = Some(pos);
                break;
            }
        }
    }
    let eocd = eocd_pos.ok_or_else(|| "Missing ZIP End-of-Central-Directory record".to_string())?;
    let cd_size = read_u32_le(zip_bytes, eocd + 12).ok_or("Invalid ZIP CD size")? as usize;
    let cd_offset = read_u32_le(zip_bytes, eocd + 16).ok_or("Invalid ZIP CD offset")? as usize;
    let cd_end = cd_offset
        .checked_add(cd_size)
        .filter(|&end| end <= eocd)
        .ok_or_else(|| "Corrupt ZIP central directory bounds".to_string())?;

    let mut entries = BTreeMap::new();
    let mut cursor = cd_offset;
    while cursor + 46 <= cd_end {
        if zip_bytes.get(cursor..cursor + 4) != Some(&[0x50, 0x4b, 0x01, 0x02][..]) {
            return Err("Corrupt ZIP central directory entry signature".to_string());
        }
        let method = read_u16_le(zip_bytes, cursor + 10).ok_or("Missing ZIP method")?;
        let comp_size = read_u32_le(zip_bytes, cursor + 20).ok_or("Missing comp_size")? as usize;
        let fname_len = read_u16_le(zip_bytes, cursor + 28).ok_or("Missing fname_len")? as usize;
        let extra_len = read_u16_le(zip_bytes, cursor + 30).ok_or("Missing extra_len")? as usize;
        let comment_len =
            read_u16_le(zip_bytes, cursor + 32).ok_or("Missing comment_len")? as usize;
        let local_off = read_u32_le(zip_bytes, cursor + 42).ok_or("Missing local_off")? as usize;

        let name_start = cursor + 46;
        let name_end = name_start + fname_len;
        let name_bytes = zip_bytes
            .get(name_start..name_end)
            .ok_or("Truncated ZIP entry name")?;
        let name = String::from_utf8_lossy(name_bytes).into_owned();

        cursor = name_end + extra_len + comment_len;

        if name.ends_with('/') || (!name.starts_with("OEBPS/") && name != "mimetype") {
            continue;
        }
        if zip_bytes.get(local_off..local_off + 4) != Some(&[0x50, 0x4b, 0x03, 0x04][..]) {
            return Err(format!("Invalid local header for ZIP entry '{name}'"));
        }
        let loc_fname_len =
            read_u16_le(zip_bytes, local_off + 26).ok_or("Missing local fname_len")? as usize;
        let loc_extra_len =
            read_u16_le(zip_bytes, local_off + 28).ok_or("Missing local extra_len")? as usize;
        let data_start = local_off + 30 + loc_fname_len + loc_extra_len;
        let data_end = data_start
            .checked_add(comp_size)
            .filter(|&end| end <= zip_bytes.len())
            .ok_or_else(|| format!("Truncated compressed data for '{name}'"))?;
        let raw_slice = &zip_bytes[data_start..data_end];
        let decoded = match method {
            0 => raw_slice.to_vec(),
            8 => {
                let mut dec = DeflateDecoder::new(raw_slice);
                let mut out = Vec::new();
                dec.read_to_end(&mut out)
                    .map_err(|e| format!("Failed inflating EPUB entry '{name}': {e}"))?;
                out
            }
            other => {
                return Err(format!(
                    "Unsupported ZIP compression method {other} for '{name}'"
                ));
            }
        };
        entries.insert(name, decoded);
    }

    Ok(entries)
}

fn unescape_xml_entities(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        rest = &rest[amp + 1..];
        if let Some(semi) = rest.find(';').filter(|&i| i <= 12) {
            let entity = &rest[..semi];
            let replaced = match entity {
                "amp" => Some('&'),
                "lt" => Some('<'),
                "gt" => Some('>'),
                "quot" => Some('"'),
                "apos" | "#39" => Some('\''),
                "nbsp" => Some(' '),
                s if s.starts_with("#x") || s.starts_with("#X") => u32::from_str_radix(&s[2..], 16)
                    .ok()
                    .and_then(char::from_u32),
                s if s.starts_with('#') => s[1..].parse::<u32>().ok().and_then(char::from_u32),
                _ => None,
            };
            if let Some(ch) = replaced {
                out.push(ch);
                rest = &rest[semi + 1..];
                continue;
            }
        }
        out.push('&');
    }
    out.push_str(rest);
    out
}

fn extract_tag_inner(doc: &str, open_tag: &str, close_tag: &str) -> Option<String> {
    let start = doc.find(open_tag)?;
    let after_open = doc[start..].find('>')? + start + 1;
    let end = doc[after_open..].rfind(close_tag)? + after_open;
    Some(doc[after_open..end].to_string())
}

fn strip_xhtml_to_text(xhtml: &str) -> String {
    let body = extract_tag_inner(xhtml, "<body", "</body>").unwrap_or_else(|| xhtml.to_string());
    let mut out = String::with_capacity(body.len());
    let mut in_tag = false;
    let mut tag_buf = String::new();
    for ch in body.chars() {
        if in_tag {
            if ch == '>' {
                in_tag = false;
                let tag_lower = tag_buf.trim().to_ascii_lowercase();
                if matches!(
                    tag_lower.as_str(),
                    "/p" | "/h1" | "/h2" | "/h3" | "/dt" | "/dd" | "/section" | "/li"
                ) {
                    if !out.ends_with("\n\n") {
                        out.push_str("\n\n");
                    }
                } else if tag_lower.starts_with("br") {
                    out.push('\n');
                }
                tag_buf.clear();
            } else {
                tag_buf.push(ch);
            }
        } else if ch == '<' {
            in_tag = true;
            tag_buf.clear();
        } else {
            out.push(ch);
        }
    }
    let decoded = unescape_xml_entities(&out);
    decoded
        .lines()
        .map(str::trim)
        .collect::<Vec<_>>()
        .join("\n")
}

#[derive(Debug, Clone)]
enum DocBlock {
    Heading1(String),
    Heading2(String),
    Paragraph(String),
}

fn parse_xhtml_blocks(xhtml: &str) -> Vec<DocBlock> {
    let body = extract_tag_inner(xhtml, "<body", "</body>").unwrap_or_else(|| xhtml.to_string());
    let mut blocks = Vec::new();
    let mut cur = body.as_str();
    while let Some(open) = cur.find('<') {
        cur = &cur[open..];
        let (tag_name, is_h1, is_h2) = if cur.starts_with("<h1") {
            ("</h1>", true, false)
        } else if cur.starts_with("<h2") {
            ("</h2>", false, true)
        } else if cur.starts_with("<p") {
            ("</p>", false, false)
        } else if cur.starts_with("<dt") {
            ("</dt>", false, true)
        } else if cur.starts_with("<dd") {
            ("</dd>", false, false)
        } else {
            if let Some(gt) = cur.find('>') {
                cur = &cur[gt + 1..];
                continue;
            }
            break;
        };
        let Some(gt) = cur.find('>') else { break };
        cur = &cur[gt + 1..];
        let Some(end) = cur.find(tag_name) else { break };
        let inner_raw = &cur[..end];
        cur = &cur[end + tag_name.len()..];
        // Strip inline HTML tags inside `<p>` (e.g. `<strong>`, `<a>`).
        let mut plain = String::with_capacity(inner_raw.len());
        let mut inside = false;
        for ch in inner_raw.chars() {
            if inside {
                if ch == '>' {
                    inside = false;
                }
            } else if ch == '<' {
                inside = true;
            } else {
                plain.push(ch);
            }
        }
        let cleaned = unescape_xml_entities(&plain).trim().to_string();
        if cleaned.is_empty() {
            continue;
        }
        if is_h1 {
            blocks.push(DocBlock::Heading1(cleaned));
        } else if is_h2 {
            blocks.push(DocBlock::Heading2(cleaned));
        } else {
            blocks.push(DocBlock::Paragraph(cleaned));
        }
    }
    blocks
}

fn collect_epub_chapters(entries: &BTreeMap<String, Vec<u8>>) -> Vec<(String, String, String)> {
    let mut chapters = Vec::new();
    for (name, bytes) in entries {
        let is_chap = name.starts_with("OEBPS/chap_") && name.ends_with(".xhtml");
        if !is_chap {
            continue;
        }
        let raw = String::from_utf8_lossy(bytes).into_owned();
        let title = extract_tag_inner(&raw, "<h1", "</h1>")
            .map(|s| unescape_xml_entities(&s).trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| name.trim_start_matches("OEBPS/").to_string());
        let body = extract_tag_inner(&raw, "<body", "</body>").unwrap_or(raw);
        let id = name
            .trim_start_matches("OEBPS/")
            .trim_end_matches(".xhtml")
            .to_string();
        chapters.push((id, title, body));
    }
    chapters
}

fn load_decompressed_book(book_id: &str, asset_file: &str) -> Result<Arc<String>, String> {
    static BOOK_CACHE: OnceLock<Mutex<HashMap<String, Arc<String>>>> = OnceLock::new();
    let cache = BOOK_CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    if let Ok(guard) = cache.lock()
        && let Some(hit) = guard.get(book_id)
    {
        return Ok(Arc::clone(hit));
    }

    let path = find_ebook_path(asset_file)
        .ok_or_else(|| format!("Bundled public-domain ebook asset '{asset_file}' not found"))?;
    let raw_bytes =
        fs::read(&path).map_err(|e| format!("Failed reading ebook {}: {e}", path.display()))?;

    let text = if asset_file.ends_with(".epub") {
        let entries = extract_epub_entries(&raw_bytes)?;
        let mut combined = String::new();
        for (name, data) in &entries {
            if name == "OEBPS/titlepage.xhtml"
                || (name.starts_with("OEBPS/chap_") && name.ends_with(".xhtml"))
            {
                let xhtml = String::from_utf8_lossy(data);
                if !combined.is_empty() {
                    combined.push_str("\n\n");
                }
                combined.push_str(&strip_xhtml_to_text(&xhtml));
            }
        }
        if combined.is_empty() {
            return Err(format!(
                "No readable XHTML chapters inside EPUB '{}'",
                path.display()
            ));
        }
        combined
    } else {
        let mut decoder = GzDecoder::new(&raw_bytes[..]);
        let mut out = String::new();
        decoder
            .read_to_string(&mut out)
            .map_err(|e| format!("Failed decompressing ebook {}: {e}", path.display()))?;
        out
    };

    let arc = Arc::new(text);
    if let Ok(mut guard) = cache.lock() {
        guard.insert(book_id.to_string(), Arc::clone(&arc));
    }
    Ok(arc)
}

fn html_escape(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    for ch in raw.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}

fn render_library_book_html(def: &BookDef, entries: &BTreeMap<String, Vec<u8>>) -> String {
    let chapters = collect_epub_chapters(entries);
    let mut toc_links = String::new();
    let mut sections_html = String::new();
    for (id, title, body) in &chapters {
        let escaped_title = html_escape(title);
        toc_links.push_str(&format!("<li><a href=\"#{id}\">{escaped_title}</a></li>\n"));
        sections_html.push_str(&format!(
            "<article id=\"{id}\" class=\"chapter\">\n{body}\n</article>\n"
        ));
    }
    format!(
        r#"<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8"/>
  <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
  <title>{title}</title>
  <style>
    :root {{ --bg:#0d1018; --fg:#ebedf2; --muted:#9aa3b5; --card:#171c29; --accent:#5ac8fa; --border:#2b3347; }}
    body.light {{ --bg:#fbfaf6; --fg:#1d1e22; --muted:#5c616e; --card:#f2efe6; --accent:#007aff; --border:#dcd6c8; }}
    body.sepia {{ --bg:#f4ecd8; --fg:#3b2f21; --muted:#6f5c46; --card:#eadec3; --accent:#9b5418; --border:#d4c3a1; }}
    * {{ box-sizing:border-box; }}
    body {{ margin:0; background:var(--bg); color:var(--fg); font-family:Georgia,'Times New Roman',serif; font-size:18px; line-height:1.68; transition:background .15s,color .15s; }}
    header.bar {{ position:sticky; top:0; z-index:20; display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:8px; padding:10px 18px; background:var(--card); border-bottom:1px solid var(--border); font-family:system-ui,-apple-system,sans-serif; }}
    .brand {{ font-weight:700; font-size:14px; max-width:52vw; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }}
    .controls {{ display:flex; gap:6px; flex-wrap:wrap; align-items:center; }}
    button {{ cursor:pointer; border:1px solid var(--border); background:var(--bg); color:var(--fg); border-radius:8px; padding:5px 10px; font-size:12px; font-weight:600; }}
    button:hover {{ border-color:var(--accent); color:var(--accent); }}
    .layout {{ display:flex; max-width:1180px; margin:0 auto; }}
    nav#toc {{ width:280px; flex-shrink:0; padding:18px 14px; border-right:1px solid var(--border); max-height:calc(100vh - 54px); position:sticky; top:54px; overflow-y:auto; font-family:system-ui,-apple-system,sans-serif; font-size:13px; }}
    nav#toc.hidden {{ display:none; }}
    nav#toc h2 {{ font-size:12px; text-transform:uppercase; letter-spacing:.08em; color:var(--muted); margin:0 0 10px 0; }}
    nav#toc ol {{ padding-left:18px; margin:0; }}
    nav#toc li {{ margin:6px 0; }}
    nav#toc a {{ color:var(--fg); text-decoration:none; }}
    nav#toc a:hover {{ color:var(--accent); text-decoration:underline; }}
    main {{ flex:1; min-width:0; padding:26px 22px 64px; max-width:68ch; margin:0 auto; }}
    .provenance {{ background:var(--card); border:1px solid var(--border); border-radius:12px; padding:16px 18px; margin-bottom:28px; font-family:system-ui,-apple-system,sans-serif; font-size:13px; }}
    .provenance h1 {{ margin:0 0 6px 0; font-size:24px; line-height:1.25; font-family:Georgia,serif; }}
    .provenance a {{ color:var(--accent); }}
    article.chapter {{ margin-bottom:44px; padding-bottom:24px; border-bottom:1px solid var(--border); }}
    article.chapter h1 {{ font-family:system-ui,-apple-system,sans-serif; font-size:1.35em; color:var(--accent); margin-top:0; }}
    article.chapter h2 {{ font-family:system-ui,-apple-system,sans-serif; font-size:1.1em; margin-top:1.4em; }}
    article.chapter p {{ margin:0 0 0.95em 0; text-align:justify; }}
    @media (max-width:840px) {{ nav#toc {{ position:fixed; left:0; top:52px; bottom:0; background:var(--card); z-index:19; box-shadow:0 8px 28px #0006; }} }}
  </style>
</head>
<body class="sepia">
  <header class="bar">
    <div class="brand">{title} — {author}</div>
    <div class="controls">
      <button onclick="document.getElementById('toc').classList.toggle('hidden')">Contents</button>
      <button onclick="setTheme('sepia')">Sepia</button>
      <button onclick="setTheme('light')">Light</button>
      <button onclick="setTheme('dark')">Dark</button>
      <button onclick="adjFont(-1)">A-</button>
      <button onclick="adjFont(1)">A+</button>
    </div>
  </header>
  <div class="layout">
    <nav id="toc" class="hidden">
      <h2>Chapters ({chap_count})</h2>
      <ol>{toc_links}</ol>
    </nav>
    <main id="reader">
      <div class="provenance">
        <h1>{title}</h1>
        <div><strong>Author / Translator:</strong> {author} ({year})</div>
        <div><strong>Edition:</strong> {edition}</div>
        <div><strong>License:</strong> {license}</div>
        <div><strong>Archival Record:</strong> <a href="{url}" target="_blank" rel="noopener">{url}</a></div>
      </div>
      {sections_html}
    </main>
  </div>
  <script>
    let sz = 18;
    function setTheme(t) {{ document.body.className = t === 'dark' ? '' : t; }}
    function adjFont(d) {{ sz = Math.min(28, Math.max(13, sz + d)); document.getElementById('reader').style.fontSize = sz + 'px'; }}
  </script>
</body>
</html>
"#,
        title = html_escape(def.title),
        author = html_escape(def.author),
        year = html_escape(def.original_year),
        edition = html_escape(def.edition_note),
        license = html_escape(def.license),
        url = html_escape(def.source_url),
        chap_count = chapters.len(),
        toc_links = toc_links,
        sections_html = sections_html,
    )
}

fn sanitize_pdf_winansi(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        let mapped = match ch {
            '\u{2018}' | '\u{2019}' => '\'',
            '\u{201C}' | '\u{201D}' => '"',
            '\u{2013}' | '\u{2014}' => '-',
            '\u{2026}' => '.',
            '\u{00A0}' | '\t' | '\n' | '\r' => ' ',
            'ā' | 'Ā' => {
                if ch.is_uppercase() {
                    'A'
                } else {
                    'a'
                }
            }
            'ī' | 'Ī' => {
                if ch.is_uppercase() {
                    'I'
                } else {
                    'i'
                }
            }
            'ū' | 'Ū' => {
                if ch.is_uppercase() {
                    'U'
                } else {
                    'u'
                }
            }
            'ṛ' | 'ṝ' | 'Ṛ' => {
                if ch.is_uppercase() {
                    'R'
                } else {
                    'r'
                }
            }
            'ś' | 'ṣ' | 'Ś' | 'Ṣ' => {
                if ch.is_uppercase() {
                    'S'
                } else {
                    's'
                }
            }
            'ṇ' | 'ṅ' | 'ñ' | 'Ṇ' => {
                if ch.is_uppercase() {
                    'N'
                } else {
                    'n'
                }
            }
            'ṭ' | 'Ṭ' => {
                if ch.is_uppercase() {
                    'T'
                } else {
                    't'
                }
            }
            'ḍ' | 'Ḍ' => {
                if ch.is_uppercase() {
                    'D'
                } else {
                    'd'
                }
            }
            'ṁ' | 'ṃ' | 'Ṃ' => {
                if ch.is_uppercase() {
                    'M'
                } else {
                    'm'
                }
            }
            'ḥ' | 'Ḥ' => {
                if ch.is_uppercase() {
                    'H'
                } else {
                    'h'
                }
            }
            ' '..='~' => ch,
            c if (0xA0..=0xFF).contains(&(c as u32)) => c,
            _ => ' ',
        };
        out.push(mapped);
    }
    out
}

fn pdf_escape_bytes(winansi_text: &str) -> Vec<u8> {
    let mut out = Vec::with_capacity(winansi_text.len() + 8);
    out.push(b'(');
    for ch in winansi_text.chars() {
        let code = ch as u32;
        let b = if code <= 0xFF { code as u8 } else { b' ' };
        if b == b'(' || b == b')' || b == b'\\' {
            out.push(b'\\');
        }
        out.push(b);
    }
    out.push(b')');
    out
}

fn wrap_words(text: &str, max_cols: usize) -> Vec<String> {
    let sanitized = sanitize_pdf_winansi(text);
    let mut lines = Vec::new();
    let mut cur = String::new();
    for word in sanitized.split_whitespace() {
        if cur.is_empty() {
            cur.push_str(word);
        } else if cur.len() + 1 + word.len() <= max_cols {
            cur.push(' ');
            cur.push_str(word);
        } else {
            lines.push(std::mem::take(&mut cur));
            cur.push_str(word);
        }
    }
    if !cur.is_empty() {
        lines.push(cur);
    }
    lines
}

fn emit_pdf_line(stream: &mut Vec<u8>, font: &str, size: f32, x: f32, y: f32, text: &str) {
    stream.extend_from_slice(format!("BT {font} {size} Tf {x:.0} {y:.1} Td ").as_bytes());
    stream.extend_from_slice(&pdf_escape_bytes(text));
    stream.extend_from_slice(b" Tj ET\n");
}

fn render_library_book_pdf(
    def: &BookDef,
    entries: &BTreeMap<String, Vec<u8>>,
) -> Result<Vec<u8>, String> {
    let mut page_streams: Vec<Vec<u8>> = Vec::new();
    // Title page
    {
        let mut s = Vec::with_capacity(2048);
        let mut y = 690.0f32;
        for line in wrap_words(def.title, 48) {
            emit_pdf_line(&mut s, "/F2", 18.0, 54.0, y, &line);
            y -= 24.0;
        }
        y -= 10.0;
        for (label, val) in [
            ("Author / Translator", def.author),
            ("Date", def.original_year),
            ("License", def.license),
            ("Edition", def.edition_note),
            ("Archive URL", def.source_url),
            ("Summary", def.summary),
        ] {
            for (idx, line) in wrap_words(&format!("{label}: {val}"), 82)
                .iter()
                .enumerate()
            {
                emit_pdf_line(
                    &mut s,
                    if idx == 0 { "/F2" } else { "/F1" },
                    11.0,
                    54.0,
                    y,
                    line,
                );
                y -= 15.0;
                if y < 72.0 {
                    break;
                }
            }
            y -= 6.0;
        }
        page_streams.push(s);
    }

    let mut cur_stream = Vec::<u8>::with_capacity(8192);
    let mut y = 730.0f32;
    let running_hdr: String = sanitize_pdf_winansi(def.title).chars().take(72).collect();

    let flush_page = |stream: &mut Vec<u8>, pages: &mut Vec<Vec<u8>>, y_pos: &mut f32| {
        if stream.is_empty() {
            return;
        }
        let page_num = pages.len() + 1;
        emit_pdf_line(stream, "/F1", 8.5, 54.0, 762.0, &running_hdr);
        emit_pdf_line(stream, "/F1", 8.5, 286.0, 32.0, &format!("Page {page_num}"));
        pages.push(std::mem::take(stream));
        *y_pos = 730.0;
    };

    for (name, bytes) in entries {
        if !(name.starts_with("OEBPS/chap_") && name.ends_with(".xhtml")) {
            continue;
        }
        let xhtml = String::from_utf8_lossy(bytes);
        for blk in parse_xhtml_blocks(&xhtml) {
            let (text, width, font, size, dy, min_y, gap_after, flush_if_low) = match blk {
                DocBlock::Heading1(h) => (
                    h,
                    64usize,
                    "/F2",
                    13.5f32,
                    18.0f32,
                    64.0f32,
                    6.0f32,
                    Some(680.0f32),
                ),
                DocBlock::Heading2(h) => (h, 74, "/F2", 11.5, 15.0, 86.0, 4.0, Some(86.0)),
                DocBlock::Paragraph(p) => (p, 88, "/F1", 10.5, 14.0, 58.0, 5.0, None),
            };
            if let Some(low) = flush_if_low
                && y < low
                && !cur_stream.is_empty()
            {
                flush_page(&mut cur_stream, &mut page_streams, &mut y);
            }
            for line in wrap_words(&text, width) {
                if y < min_y {
                    flush_page(&mut cur_stream, &mut page_streams, &mut y);
                }
                emit_pdf_line(&mut cur_stream, font, size, 54.0, y, &line);
                y -= dy;
            }
            y -= gap_after;
        }
    }
    if !cur_stream.is_empty() {
        flush_page(&mut cur_stream, &mut page_streams, &mut y);
    }

    // Object numbering:
    // 1: Catalog, 2: Pages, 3: Font F1 (Times-Roman), 4: Font F2 (Times-Bold)
    // For each page i in 0..N:
    //   page obj id = 5 + i*2
    //   content stream obj id = 6 + i*2
    let page_count = page_streams.len();
    let total_objs = 4 + page_count * 2;
    let mut offsets = vec![0usize; total_objs + 1];
    let mut pdf = Vec::<u8>::with_capacity(page_count * 2048);
    pdf.extend_from_slice(b"%PDF-1.4\n%\xE2\xE3\xCF\xD3\n");

    let push_obj = |id: usize, body: &[u8], out: &mut Vec<u8>, offs: &mut Vec<usize>| {
        offs[id] = out.len();
        out.extend_from_slice(format!("{id} 0 obj\n").as_bytes());
        out.extend_from_slice(body);
        out.extend_from_slice(b"\nendobj\n");
    };

    push_obj(
        1,
        b"<< /Type /Catalog /Pages 2 0 R >>",
        &mut pdf,
        &mut offsets,
    );

    let kids: String = (0..page_count)
        .map(|i| format!("{} 0 R", 5 + i * 2))
        .collect::<Vec<_>>()
        .join(" ");
    push_obj(
        2,
        format!("<< /Type /Pages /Count {page_count} /Kids [{kids}] >>").as_bytes(),
        &mut pdf,
        &mut offsets,
    );
    push_obj(
        3,
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman /Encoding /WinAnsiEncoding >>",
        &mut pdf,
        &mut offsets,
    );
    push_obj(
        4,
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Bold /Encoding /WinAnsiEncoding >>",
        &mut pdf,
        &mut offsets,
    );

    for (i, raw_stream) in page_streams.iter().enumerate() {
        let page_id = 5 + i * 2;
        let content_id = 6 + i * 2;
        push_obj(
            page_id,
            format!(
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents {content_id} 0 R >>"
            )
            .as_bytes(),
            &mut pdf,
            &mut offsets,
        );

        let mut enc = ZlibEncoder::new(Vec::new(), Compression::fast());
        enc.write_all(raw_stream)
            .map_err(|e| format!("PDF stream compress error: {e}"))?;
        let compressed = enc
            .finish()
            .map_err(|e| format!("PDF stream finalize error: {e}"))?;

        offsets[content_id] = pdf.len();
        pdf.extend_from_slice(
            format!(
                "{content_id} 0 obj\n<< /Length {} /Filter /FlateDecode >>\nstream\n",
                compressed.len()
            )
            .as_bytes(),
        );
        pdf.extend_from_slice(&compressed);
        pdf.extend_from_slice(b"\nendstream\nendobj\n");
    }

    let xref_pos = pdf.len();
    pdf.extend_from_slice(format!("xref\n0 {}\n0000000000 65535 f \n", total_objs + 1).as_bytes());
    for off in offsets.iter().skip(1) {
        pdf.extend_from_slice(format!("{off:010} 00000 n \n").as_bytes());
    }
    pdf.extend_from_slice(
        format!(
            "trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n",
            total_objs + 1
        )
        .as_bytes(),
    );
    Ok(pdf)
}

pub fn export_library_book(
    book_id: &str,
    format: &str,
    out_path: Option<&str>,
) -> Result<LibraryBookExport, String> {
    let def = LIBRARY_BOOKS
        .iter()
        .find(|b| b.id.eq_ignore_ascii_case(book_id.trim()))
        .ok_or_else(|| format!("Unknown classical library book '{book_id}'"))?;

    if !def.bundled_locally || def.asset_file.is_empty() {
        return Err(format!(
            "'{}' is an external archival reference ({}). Open the archive URL in your browser.",
            def.title, def.source_url
        ));
    }

    let normalized_fmt = match format.trim().to_ascii_lowercase().as_str() {
        "epub" | "" => "epub",
        "pdf" => "pdf",
        "html" | "htm" => "html",
        other => {
            return Err(format!(
                "Unsupported export format '{other}' (expected epub, pdf, or html)"
            ));
        }
    };
    let mime_type = match normalized_fmt {
        "epub" => "application/epub+zip",
        "pdf" => "application/pdf",
        "html" => "text/html",
        _ => unreachable!(),
    };

    let src_path = find_ebook_path(def.asset_file).ok_or_else(|| {
        format!(
            "Bundled public-domain ebook asset '{}' not found",
            def.asset_file
        )
    })?;
    let epub_bytes = fs::read(&src_path)
        .map_err(|e| format!("Failed reading EPUB asset {}: {e}", src_path.display()))?;

    let target_path = match out_path.map(str::trim).filter(|s| !s.is_empty()) {
        Some(p) => PathBuf::from(p),
        None => std::env::temp_dir()
            .join("parabola_library")
            .join(format!("{}.{normalized_fmt}", def.id)),
    };
    if let Some(parent) = target_path.parent()
        && !parent.as_os_str().is_empty()
    {
        fs::create_dir_all(parent)
            .map_err(|e| format!("Failed creating export dir {}: {e}", parent.display()))?;
    }

    let out_bytes: Vec<u8> = match normalized_fmt {
        "epub" => epub_bytes,
        "html" => {
            let entries = extract_epub_entries(&epub_bytes)?;
            render_library_book_html(def, &entries).into_bytes()
        }
        "pdf" => {
            let entries = extract_epub_entries(&epub_bytes)?;
            render_library_book_pdf(def, &entries)?
        }
        _ => unreachable!(),
    };

    let tmp_target = target_path.with_extension(format!("{normalized_fmt}.tmp"));
    fs::write(&tmp_target, &out_bytes).map_err(|e| {
        format!(
            "Failed writing exported book {}: {e}",
            target_path.display()
        )
    })?;
    fs::rename(&tmp_target, &target_path).map_err(|e| {
        format!(
            "Failed finalizing exported book {}: {e}",
            target_path.display()
        )
    })?;

    Ok(LibraryBookExport {
        book: def.to_meta(),
        format: normalized_fmt.to_string(),
        mime_type: mime_type.to_string(),
        path: target_path.to_string_lossy().into_owned(),
        size_bytes: out_bytes.len(),
    })
}

pub fn read_library_book(
    book_id: &str,
    offset_chars: usize,
    max_chars: usize,
    search: Option<&str>,
) -> Result<LibraryBookExcerpt, String> {
    let def = LIBRARY_BOOKS
        .iter()
        .find(|b| b.id.eq_ignore_ascii_case(book_id.trim()))
        .ok_or_else(|| format!("Unknown classical library book '{book_id}'"))?;

    if !def.bundled_locally || def.asset_file.is_empty() {
        return Ok(LibraryBookExcerpt {
            book: def.to_meta(),
            offset_chars: 0,
            returned_chars: 0,
            total_chars: 0,
            text: format!(
                "{}\n\n{}\n\nExternal Archive URL: {}",
                def.title, def.edition_note, def.source_url
            ),
            matches: Vec::new(),
            available: false,
        });
    }

    let full = load_decompressed_book(def.id, def.asset_file)?;
    let total_chars = full.chars().count();
    let clamped_max = max_chars.clamp(128, 32_000);
    let safe_start_char = offset_chars.min(total_chars);
    let safe_end_char = (safe_start_char + clamped_max).min(total_chars);

    let start_byte = full
        .char_indices()
        .nth(safe_start_char)
        .map(|(idx, _)| idx)
        .unwrap_or(full.len());
    let end_byte = if safe_end_char >= total_chars {
        full.len()
    } else {
        full.char_indices()
            .nth(safe_end_char)
            .map(|(idx, _)| idx)
            .unwrap_or(full.len())
    };
    let slice = full[start_byte..end_byte].to_string();
    let returned_chars = slice.chars().count();

    let mut matches = Vec::new();
    if let Some(q) = search.map(str::trim).filter(|q| !q.is_empty()) {
        let q_lower = q.to_ascii_lowercase();
        let q_bytes = q_lower.as_bytes();
        let bytes = full.as_bytes();
        let mut cursor = 0usize;
        let mut prev_byte = 0usize;
        let mut prev_char = 0usize;
        while matches.len() < 16 && cursor + q_bytes.len() <= bytes.len() {
            let Some(rel) = (cursor..=bytes.len() - q_bytes.len()).position(|i| {
                bytes[i].to_ascii_lowercase() == q_bytes[0]
                    && full.is_char_boundary(i)
                    && bytes[i..i + q_bytes.len()]
                        .iter()
                        .zip(q_bytes.iter())
                        .all(|(a, b)| a.to_ascii_lowercase() == *b)
            }) else {
                break;
            };
            let match_byte = cursor + rel;
            prev_char += full[prev_byte..match_byte].chars().count();
            prev_byte = match_byte;
            let win_start = full[..match_byte]
                .char_indices()
                .rev()
                .nth(44)
                .map(|(b, _)| b)
                .unwrap_or(0);
            let win_end = full[match_byte..]
                .char_indices()
                .nth(115)
                .map(|(b, _)| match_byte + b)
                .unwrap_or(full.len());
            matches.push(LibrarySearchHit {
                offset_chars: prev_char,
                snippet: full[win_start..win_end].replace('\n', " "),
            });
            cursor = match_byte + q_bytes.len().max(1);
            while cursor < full.len() && !full.is_char_boundary(cursor) {
                cursor += 1;
            }
        }
    }

    Ok(LibraryBookExcerpt {
        book: def.to_meta(),
        offset_chars: safe_start_char,
        returned_chars,
        total_chars,
        text: slice,
        matches,
        available: true,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The Synastry suite ships with its own article set; every article must
    /// carry sources, since every claim in PARABOLA is traceable to the library.
    #[test]
    fn synastry_articles_exist_with_sources() {
        for slug in [
            "kb://synastry/overview",
            "kb://synastry/overlay-method",
            "kb://synastry/key-contacts",
            "kb://synastry/composite",
            "kb://synastry/davison",
            "kb://synastry/timing",
            "kb://synastry/vedic-matching",
            "kb://synastry/ancient-nativities",
            "kb://synastry/beyond-romance",
            "kb://synastry/cautions",
        ] {
            let art = get_knowledge_article(slug).unwrap_or_else(|| panic!("{slug} missing"));
            assert!(!art.sources.is_empty(), "{slug} needs sources");
            assert!(!art.astrology.trim().is_empty(), "{slug} needs body text");
            assert_eq!(art.category, "relationships", "{slug} category");
        }
    }

    /// The source library had Al-Biruni's India labelled as this book, which it does not hold.
    #[test]
    fn al_birunis_india_is_not_credited_to_hunter() {
        for text in [
            include_str!("../../../assets/knowledge/kb_expansions.json"),
            include_str!("../../../assets/knowledge/kb_stars.json"),
        ] {
            assert!(!text.contains("W. W. Hunter") && !text.contains("Indian Empire"));
        }
    }

    #[test]
    fn argumentarium_links_stay_hidden_until_written() {
        let def = ARTICLES
            .iter()
            .find(|d| d.slug == "kb://traditions/the-magi-and-the-star-of-bethlehem")
            .expect("Magi article");
        assert!(def.related_slugs.iter().any(|s| s.starts_with(UNWRITTEN_SECTION)));
        let art = to_article(def);
        assert!(art.related_slugs.iter().all(|s| !s.starts_with(UNWRITTEN_SECTION)));
        assert!(art.related_slugs.contains(&"kb://cycles/great-conjunction".to_string()));
    }

    #[test]
    fn jewish_lens_has_its_article_and_all_twelve_letters() {
        assert_eq!(normalize_tradition_id("Kabbalah"), "jewish");
        let lens = vec!["jewish".to_string()];
        let found = list_knowledge_articles_filtered(None, None, Some(&lens), None, true);
        assert!(found.iter().any(|a| a.slug == "kb://traditions/jewish-and-kabbalistic-astrology"));
        for (sign, letter, month) in HEBREW_LETTERS {
            let art = get_knowledge_article(&format!("kb://signs/{sign}")).expect(sign);
            assert!(art.factoids.iter().any(|f| f.tradition == "jewish" && f.text.contains(letter) && f.text.contains(month)), "{sign}");
            assert!(art.factoids.iter().any(|f| f.tradition == "medical"), "{sign}");
        }
    }

    #[test]
    fn human_design_lens_stays_hidden_until_unlocked() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_kb_hd_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);
        let hidden = |root: &Path| -> (usize, bool, bool, bool) {
            let listed =
                list_knowledge_articles_filtered_in_root(root, None, None, None, None, true);
            let searched = list_knowledge_articles_filtered_in_root(
                root,
                None,
                Some("bodygraph"),
                None,
                None,
                true,
            );
            (
                listed
                    .iter()
                    .filter(|a| a.slug.starts_with("kb://human-design/"))
                    .count(),
                searched
                    .iter()
                    .any(|a| a.slug == "kb://human-design/centres"),
                get_knowledge_article_in_root(root, "kb://human-design/gates").is_some(),
                list_tradition_lenses_in_root(root)
                    .iter()
                    .any(|l| l.id == "human_design"),
            )
        };

        // The entrance stays visible and searchable while locked.
        assert!(get_knowledge_article_in_root(&tmp, "kb://traditions/human-design").is_some());
        let found = list_knowledge_articles_filtered_in_root(
            &tmp,
            None,
            Some("projector"),
            None,
            None,
            true,
        );
        assert!(
            found
                .iter()
                .any(|a| a.slug == "kb://traditions/human-design")
        );
        assert_eq!(hidden(&tmp), (0, false, false, false));

        crate::ui_theme::set_experiment_unlocked_in_root(&tmp, "human_design", true).unwrap();
        assert_eq!(hidden(&tmp), (7, true, true, true));
        let lens = vec!["human_design".to_string()];
        let in_lens =
            list_knowledge_articles_filtered_in_root(&tmp, None, None, Some(&lens), None, true);
        assert_eq!(in_lens.len(), 7);

        crate::ui_theme::set_experiment_unlocked_in_root(&tmp, "human_design", false).unwrap();
        assert_eq!(hidden(&tmp), (0, false, false, false));
        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn zodiac_article_deep_links_match_make_knowledge_deep_link() {
        let all = crate::knowledge_zodiac::sign_articles()
            .iter()
            .chain(crate::knowledge_zodiac::decan_articles())
            .chain(crate::knowledge_zodiac::nakshatra_articles())
            .chain(crate::knowledge_zodiac::house_articles());
        for a in all {
            assert_eq!(
                a.deep_link_uri,
                make_knowledge_deep_link(&a.slug),
                "{}",
                a.slug
            );
        }
    }

    #[test]
    fn knowledge_lookup_normalizes_deep_links_and_aspect_angles() {
        let saturn =
            get_knowledge_article("parabola://v1/knowledge/transits/saturn-return?caseId=abc")
                .expect("Saturn Return article must exist");
        assert_eq!(saturn.slug, "kb://transits/saturn-return");
        assert_eq!(
            saturn.deep_link_uri,
            "parabola://v1/knowledge/transits/saturn-return"
        );
        assert_eq!(
            saturn.preset_query_key.as_deref(),
            Some("saturn_return_approaching")
        );

        let planetarium_jup = get_knowledge_article("kb://planetarium/bodies/jupiter")
            .expect("Planetarium alias should resolve to NASA Jupiter article");
        assert_eq!(planetarium_jup.slug, "kb://bodies/jupiter");
        assert_eq!(planetarium_jup.nasa_id.as_deref(), Some("PIA22946"));

        let gc = get_knowledge_article("kb://astronomy/galactic-center")
            .expect("Galactic Center article must exist");
        assert_eq!(gc.nasa_id.as_deref(), Some("PIA12348"));
        assert!(!gc.science_facts.is_empty());

        assert!(get_knowledge_article("kb://astronomy/syzygy").is_some());
        assert!(get_knowledge_article("kb://astronomy/perigee-apogee-apsides").is_some());
        assert!(list_knowledge_articles(Some("bodies"), None).len() >= 13);
        assert!(list_knowledge_articles(Some("astronomy"), None).len() >= 8);
        assert!(list_knowledge_articles(Some("transits"), None).len() >= 9);

        assert_eq!(
            knowledge_link_for_aspect(0.0).slug,
            "kb://aspects/conjunction"
        );
        assert_eq!(knowledge_link_for_aspect(90.0).slug, "kb://aspects/square");
        assert_eq!(
            knowledge_link_for_aspect(51.43).slug,
            "kb://aspects/custom-harmonic"
        );
        assert_eq!(
            knowledge_link_for_moon_phase(4).slug,
            "kb://lunations/full-moon"
        );
    }

    #[test]
    fn reads_and_searches_and_exports_bundled_public_domain_ebooks() {
        let books = list_library_books();
        assert_eq!(books.len(), 13);
        assert!(
            books
                .iter()
                .any(|b| b.id == "surya_siddhanta_1860" && b.tradition == "jyotish_sidereal")
        );
        assert!(
            books
                .iter()
                .any(|b| b.id == "varahamihira_brihat_jataka_1885")
        );
        assert!(
            books
                .iter()
                .any(|b| b.id == "varahamihira_brihat_samhita_1884")
        );
        assert!(
            books
                .iter()
                .any(|b| b.id == "brennand_hindu_astronomy_1896")
        );
        assert!(books.iter().any(|b| b.id == "allen_star_names_1899"));
        assert!(
            books
                .iter()
                .any(|b| b.id == "newcomb_spherical_astronomy_1906")
        );
        assert!(
            books
                .iter()
                .any(|b| b.id == "bphs_parashara_ref" && !b.bundled_locally)
        );

        for b in books.iter().filter(|b| b.bundled_locally) {
            let excerpt = read_library_book(&b.id, 0, 600, Some("Sun")).unwrap();
            assert!(excerpt.available);
            assert!(excerpt.total_chars > 50_000, "{} too small", b.id);
            assert!(!excerpt.text.is_empty());
        }

        let surya = read_library_book("surya_siddhanta_1860", 0, 600, Some("Jupiter")).unwrap();
        assert!(surya.available);
        assert!(surya.total_chars > 900_000);

        let valens = read_library_book("valens_anthologies_ref", 0, 500, None).unwrap();
        assert!(!valens.available);
        assert!(
            valens
                .text
                .contains("https://archive.org/details/bub_gb_OQ_gAAAAMAAJ")
        );

        let tmp = std::env::temp_dir().join(format!(
            "parabola_lib_export_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let epub_path = tmp.join("ptolemy.epub");
        let epub_exp = export_library_book(
            "ptolemy_tetrabiblos",
            "epub",
            Some(epub_path.to_str().unwrap()),
        )
        .unwrap();
        assert_eq!(epub_exp.mime_type, "application/epub+zip");
        let epub_bytes = fs::read(&epub_path).unwrap();
        assert!(epub_bytes.starts_with(b"PK\x03\x04"));

        let html_path = tmp.join("surya.html");
        let html_exp = export_library_book(
            "surya_siddhanta_1860",
            "html",
            Some(html_path.to_str().unwrap()),
        )
        .unwrap();
        assert_eq!(html_exp.mime_type, "text/html");
        let html_str = fs::read_to_string(&html_path).unwrap();
        assert!(html_str.contains("<!DOCTYPE html>"));
        assert!(html_str.contains("Surya-Siddhanta"));

        let pdf_path = tmp.join("galileo.pdf");
        let pdf_exp = export_library_book(
            "galileo_sidereus_nuncius",
            "pdf",
            Some(pdf_path.to_str().unwrap()),
        )
        .unwrap();
        assert_eq!(pdf_exp.mime_type, "application/pdf");
        let pdf_bytes = fs::read(&pdf_path).unwrap();
        assert!(pdf_bytes.starts_with(b"%PDF-1.4"));
        assert!(pdf_bytes.ends_with(b"%%EOF\n"));

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn user_contributions_factoids_and_tradition_lenses_persist_hermetically() {
        let tmp = std::env::temp_dir().join(format!(
            "parabola_kb_user_test_{}",
            chrono::Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = fs::create_dir_all(&tmp);

        let created = upsert_user_knowledge_article_in_root(
            &tmp,
            UserKnowledgeArticleInput {
                slug: None,
                title: "Dorothean Triplicity Lords".to_string(),
                subtitle: "Day & night rulers".to_string(),
                symbol: "△".to_string(),
                category: "traditions".to_string(),
                body: "Three planetary rulers govern each elemental triplicity sequentially."
                    .to_string(),
                notes: "Check diurnal vs nocturnal chart sect.".to_string(),
                traditions: vec!["Hellenistic".to_string(), "Horary_Custom".to_string()],
                tags: vec![
                    "sect".to_string(),
                    "triplicity".to_string(),
                    "dorothean-custom".to_string(),
                ],
                related_slugs: vec!["kb://traditions/sect-hairesis".to_string()],
                factoids: Vec::new(),
            },
        )
        .unwrap();
        assert!(created.is_user_contributed);
        assert_eq!(created.slug, "kb://user/dorothean-triplicity-lords");
        assert!(created.traditions.contains(&"hellenistic".to_string()));
        assert!(created.traditions.contains(&"horary_custom".to_string()));

        // Attach a custom factoid to a built-in NASA article
        let saturn = add_knowledge_factoid_in_root(
            &tmp,
            "kb://bodies/saturn",
            KnowledgeFactoidInput {
                id: None,
                tradition: "uranian".to_string(),
                term: "Saturn/Pluto Axis".to_string(),
                text: "Custom user note on structural persistence geometry.".to_string(),
                tags: vec!["field-note".to_string()],
            },
        )
        .unwrap();
        assert!(
            saturn
                .factoids
                .iter()
                .any(|f| f.is_user_contributed && f.tradition == "uranian")
        );

        let lenses = list_tradition_lenses_in_root(&tmp);
        assert!(
            lenses
                .iter()
                .any(|l| l.id == "astronomy" && l.article_count >= 50)
        );
        assert!(
            lenses
                .iter()
                .any(|l| l.id == "horary_custom" && !l.is_builtin)
        );

        let uranian_only = list_knowledge_articles_filtered_in_root(
            &tmp,
            None,
            None,
            Some(&["uranian".to_string()]),
            None,
            true,
        );
        assert!(uranian_only.iter().any(|a| a.slug == "kb://bodies/saturn"));
        assert!(!uranian_only.iter().any(|a| a.slug == created.slug));

        let custom_tag_only = list_knowledge_articles_filtered_in_root(
            &tmp,
            None,
            None,
            None,
            Some("dorothean-custom"),
            true,
        );
        assert_eq!(custom_tag_only.len(), 1);
        assert_eq!(custom_tag_only[0].slug, created.slug);

        let attached_fid = saturn
            .factoids
            .iter()
            .find(|f| f.is_user_contributed)
            .unwrap()
            .id
            .clone();
        let after_del_f =
            delete_knowledge_factoid_in_root(&tmp, "kb://bodies/saturn", &attached_fid).unwrap();
        assert!(!after_del_f.factoids.iter().any(|f| f.id == attached_fid));

        assert!(delete_user_knowledge_article_in_root(&tmp, "kb://bodies/saturn").is_err());
        assert!(delete_user_knowledge_article_in_root(&tmp, "kb://years/age-29").is_err());
        assert!(delete_user_knowledge_article_in_root(&tmp, &created.slug).unwrap());
        assert!(get_knowledge_article_in_root(&tmp, &created.slug).is_none());

        let _ = fs::remove_dir_all(&tmp);
    }

    #[test]
    fn every_year_of_life_has_profection_firdaria_and_transits() {
        let years = list_knowledge_articles(Some("years_of_life"), None);
        assert_eq!(years.len(), (MAX_YEAR_OF_LIFE_AGE + 1) as usize);
        assert!(get_year_of_life_article(MAX_YEAR_OF_LIFE_AGE + 1).is_none());

        // Slug alias normalization
        for alias in [
            "kb://years/age-29",
            "kb://years/29",
            "kb://age/29",
            "kb://profection/29",
            "parabola://v1/knowledge/years/age-29",
        ] {
            let resolved = get_knowledge_article(alias).unwrap();
            assert_eq!(resolved.slug, "kb://years/age-29");
        }

        // Profections wrap accurately 1st..12th -> 1st..
        assert!(
            get_year_of_life_article(0)
                .unwrap()
                .title
                .contains("1st House Profection")
        );
        assert!(
            get_year_of_life_article(11)
                .unwrap()
                .title
                .contains("12th House Profection")
        );
        assert!(
            get_year_of_life_article(12)
                .unwrap()
                .title
                .contains("1st House Profection")
        );
        assert!(
            get_year_of_life_article(29)
                .unwrap()
                .title
                .contains("6th House Profection")
        );
        assert!(
            get_year_of_life_article(30)
                .unwrap()
                .title
                .contains("7th House Profection")
        );
        assert!(
            get_year_of_life_article(36)
                .unwrap()
                .title
                .contains("1st House Profection")
        );
        assert!(
            get_year_of_life_article(120)
                .unwrap()
                .title
                .contains("1st House Profection")
        );

        // Diurnal & Nocturnal Firdaria + exact Chaldean sub-periods & nodal periods
        let age0 = get_year_of_life_article(0).unwrap();
        assert!(age0.subtitle.contains("Day: Sun–Sun"));
        assert!(age0.subtitle.contains("Night: Moon–Moon"));

        let age1 = get_year_of_life_article(1).unwrap();
        assert!(age1.subtitle.contains("Day: Sun–Sun -> Sun–Venus"));

        let age29 = get_year_of_life_article(29).unwrap();
        assert!(age29.subtitle.contains("Day: Mercury–Sun -> Mercury–Venus"));
        assert!(age29.subtitle.contains("Night: Jupiter–Moon"));
        assert!(age29.subtitle.contains("Saturn Return"));
        assert!(age29.preparation_notes.contains("kb://transits/challenging-periods"));
        assert!(get_knowledge_article("kb://transits/challenging-periods").is_some());
        assert!(
            age29
                .related_slugs
                .contains(&"kb://transits/saturn-return".to_string())
        );
        assert!(
            age29
                .related_slugs
                .contains(&"kb://years/age-28".to_string())
        );
        assert!(
            age29
                .related_slugs
                .contains(&"kb://years/age-30".to_string())
        );

        let age40 = get_year_of_life_article(40).unwrap();
        assert!(
            age40
                .astrology
                .contains("Bonatti nocturnal order places North Node in 41st")
        );

        let age70 = get_year_of_life_article(70).unwrap();
        assert!(age70.subtitle.contains("Day: North Node"));
        assert!(age70.subtitle.contains("Night: North Node"));

        let age73 = get_year_of_life_article(73).unwrap();
        assert!(age73.subtitle.contains("Day: South Node"));

        let age75 = get_year_of_life_article(75).unwrap();
        assert!(age75.astrology.contains("Cycle #2"));
        assert!(age75.subtitle.contains("Day: Sun–Sun"));
        assert!(age75.subtitle.contains("Night: Moon–Moon"));

        // Major recurring transits at key ages
        assert!(
            get_year_of_life_article(8)
                .unwrap()
                .subtitle
                .contains("Venus Star Point")
        );
        assert!(
            get_year_of_life_article(12)
                .unwrap()
                .subtitle
                .contains("Jupiter Return")
        );
        assert!(
            get_year_of_life_article(19)
                .unwrap()
                .subtitle
                .contains("Nodal Return")
        );
        assert!(
            get_year_of_life_article(19)
                .unwrap()
                .subtitle
                .contains("Metonic 19y")
        );
        assert!(
            get_year_of_life_article(42)
                .unwrap()
                .subtitle
                .contains("Uranus Opp.")
        );
        assert!(
            get_year_of_life_article(42)
                .unwrap()
                .subtitle
                .contains("Neptune Square")
        );
        assert!(
            get_year_of_life_article(50)
                .unwrap()
                .subtitle
                .contains("Chiron Return")
        );
        assert!(
            get_year_of_life_article(59)
                .unwrap()
                .subtitle
                .contains("Saturn Return")
        );
        assert!(
            get_year_of_life_article(84)
                .unwrap()
                .subtitle
                .contains("Uranus Return")
        );

        // Every age carries 5 tradition-tagged lenses/factoids and ScienceFacts
        for age in 0..=MAX_YEAR_OF_LIFE_AGE {
            let art = get_year_of_life_article(age).unwrap();
            assert_eq!(art.category, "years_of_life");
            assert_eq!(
                art.factoids.len(),
                5,
                "Expected 5 lens factoids at age {age}"
            );
            assert!(
                !art.science_facts.is_empty(),
                "Expected science facts at age {age}"
            );
        }
    }

    #[test]
    fn decans_explainer_article_is_discoverable_and_tagged() {
        let dec = get_knowledge_article("kb://traditions/decans-faces")
            .expect("decans explainer article missing");
        assert_eq!(dec.category, "traditions");
        assert!(dec.astrology.contains("Chaldean"));
        assert!(dec.astrology.contains("Drekkana"));
        assert!(dec.factoids.len() >= 3);

        let hits = list_knowledge_articles(None, Some("decan"));
        assert!(
            hits.iter()
                .any(|a| a.slug == "kb://traditions/decans-faces"),
            "search for 'decan' should return kb://traditions/decans-faces"
        );
    }

    #[test]
    fn sabian_symbols_360_articles_and_overview_resolve_cleanly() {
        let overview = get_knowledge_article("kb://traditions/sabian-symbols")
            .expect("sabian overview missing");
        assert_eq!(overview.category, "traditions");
        assert_eq!(
            overview.image_asset.as_deref(),
            Some("assets/knowledge/sabian/cellarius_zodiac_wheel.jpg")
        );
        assert!(overview.astrology.contains("Marc Edmund Jones"));

        let sabians = list_knowledge_articles(Some("sabian_symbols"), None);
        assert_eq!(sabians.len(), 360);
        assert_eq!(sabians.first().unwrap().slug, "kb://sabian/aries-1");
        assert_eq!(sabians.last().unwrap().slug, "kb://sabian/pisces-30");

        let leo15 = get_knowledge_article("parabola://v1/knowledge/sabian/leo-15")
            .expect("15 Leo KB missing");
        assert!(leo15.title.contains("15° Leo"));
        assert!(leo15.subtitle.contains("15° Aquarius"));
        assert_eq!(
            leo15.image_asset.as_deref(),
            Some("assets/knowledge/sabian/leo.jpg")
        );
        assert!(
            leo15
                .nasa_credit
                .as_deref()
                .unwrap_or("")
                .contains("Urania's Mirror")
        );
        assert_eq!(leo15.factoids.len(), 3);

        let by_num = get_knowledge_article("kb://sabian/1").expect("kb://sabian/1 missing");
        assert_eq!(by_num.slug, "kb://sabian/aries-1");

        let search_hits = list_knowledge_articles(Some("sabian_symbols"), Some("Swallowtail"));
        assert_eq!(search_hits.len(), 2);
        assert!(search_hits.iter().any(|a| a.slug == "kb://sabian/libra-1"));
        assert!(search_hits.iter().any(|a| a.slug == "kb://sabian/aries-1"));
    }

    #[test]
    fn signs_decans_and_nakshatras_kb_articles_resolve_cleanly() {
        let signs = list_knowledge_articles(Some("signs"), None);
        assert_eq!(signs.len(), 12);
        assert_eq!(signs.first().unwrap().slug, "kb://signs/aries");
        assert_eq!(signs.last().unwrap().slug, "kb://signs/pisces");

        let leo = get_knowledge_article("kb://rashi/leo").expect("leo via rashi alias missing");
        assert_eq!(leo.slug, "kb://signs/leo");
        assert!(leo.subtitle.contains("Sun"));

        let decans = list_knowledge_articles(Some("decans"), None);
        assert_eq!(decans.len(), 36);
        assert_eq!(decans.first().unwrap().slug, "kb://decans/aries-1");
        assert_eq!(decans.last().unwrap().slug, "kb://decans/pisces-3");

        let aries1 = get_knowledge_article("kb://decan/aries-1").expect("aries-1 decan missing");
        assert_eq!(aries1.slug, "kb://decans/aries-1");
        assert!(aries1.subtitle.contains("Mars"));
        assert_eq!(
            get_knowledge_article("kb://decans/1").unwrap().slug,
            "kb://decans/aries-1"
        );
        let aries2 = get_knowledge_article("kb://decans/aries-2").expect("aries-2 decan missing");
        assert!(aries2.subtitle.contains("Sun"));
        assert!(aries2.subtitle.contains("Leo"));

        let naks = list_knowledge_articles(Some("nakshatras"), None);
        assert_eq!(naks.len(), 27);
        assert_eq!(naks.first().unwrap().slug, "kb://nakshatras/ashwini");
        assert_eq!(naks.last().unwrap().slug, "kb://nakshatras/revati");

        let pushya =
            get_knowledge_article("kb://naks/pushya").expect("pushya via naks alias missing");
        assert_eq!(pushya.slug, "kb://nakshatras/pushya");
        assert!(pushya.subtitle.contains("Saturn"));
        assert_eq!(
            get_knowledge_article("kb://nakshatras/27").unwrap().slug,
            "kb://nakshatras/revati"
        );
    }

    #[test]
    fn every_curated_expansion_reaches_its_article() {
        // The expansions live in one hand-curated file. Static articles pick
        // them up in `to_article`, but signs, decans, nakshatras and houses are
        // generated procedurally and used to drop the whole note set.
        let expansions = kb_expansions();
        assert_eq!(expansions.len(), 155);
        for slug in expansions.keys() {
            let article = get_knowledge_article(slug)
                .unwrap_or_else(|| panic!("expansion slug {slug} has no article"));
            assert_eq!(article.slug, *slug);
            let attached = article
                .expansion
                .unwrap_or_else(|| panic!("{slug} lost its curated expansion"));
            assert!(
                !attached.disambiguation.trim().is_empty()
                    || !attached.in_depth.trim().is_empty()
                    || !attached.disagreements.is_empty(),
                "{slug} expansion is empty"
            );
        }

        let decan = get_knowledge_article("kb://decans/aries-1").unwrap();
        let decan_note = decan.expansion.expect("dynamic decan keeps its expansion");
        assert!(
            decan_note
                .sources
                .iter()
                .any(|s| s.contains("Austin Coppock")),
            "decan expansion should cite 36 Faces: {:?}",
            decan_note.sources
        );
        let sign = get_knowledge_article("kb://signs/aries").unwrap();
        assert!(sign.expansion.is_some(), "dynamic sign keeps its expansion");
        let house = get_knowledge_article("kb://houses/1").unwrap();
        assert!(
            house.expansion.is_some(),
            "dynamic house keeps its expansion"
        );
        let naks = get_knowledge_article("kb://nakshatras/ashwini").unwrap();
        assert!(
            naks.expansion.is_some(),
            "dynamic nakshatra keeps its expansion"
        );
    }

    #[test]
    fn upsert_user_article_preserves_existing_factoids_and_related_slugs_when_omitted() {
        let dir = std::env::temp_dir().join(format!(
            "parabola_kb_preserve_{}",
            Utc::now().timestamp_nanos_opt().unwrap_or(0)
        ));
        let _ = std::fs::create_dir_all(&dir);
        let first = upsert_user_knowledge_article_in_root(
            &dir,
            UserKnowledgeArticleInput {
                slug: None,
                category: "user_notes".to_string(),
                title: "Custom Test Entry".to_string(),
                subtitle: "Original".to_string(),
                symbol: "✎".to_string(),
                body: "Body v1".to_string(),
                notes: "".to_string(),
                traditions: vec!["personal".to_string()],
                tags: vec![],
                related_slugs: vec!["kb://bodies/sun".to_string()],
                factoids: vec![KnowledgeFactoidInput {
                    id: Some("f1".to_string()),
                    tradition: "personal".to_string(),
                    term: "Note".to_string(),
                    text: "Important factoid".to_string(),
                    tags: vec![],
                }],
            },
        )
        .unwrap();
        let second = upsert_user_knowledge_article_in_root(
            &dir,
            UserKnowledgeArticleInput {
                slug: Some(first.slug.clone()),
                category: "user_notes".to_string(),
                title: "Custom Test Entry".to_string(),
                subtitle: "Edited".to_string(),
                symbol: "✎".to_string(),
                body: "Body v2".to_string(),
                notes: "".to_string(),
                traditions: vec!["personal".to_string()],
                tags: vec![],
                related_slugs: vec![],
                factoids: vec![],
            },
        )
        .unwrap();
        assert_eq!(second.astronomy, "Body v2");
        assert_eq!(second.related_slugs, vec!["kb://bodies/sun".to_string()]);
        assert_eq!(second.factoids.len(), 1);
        assert_eq!(second.factoids[0].text, "Important factoid");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn houses_12_bhavas_kb_articles_resolve_cleanly() {
        let all = list_knowledge_articles(Some("houses"), None);
        assert_eq!(all.len(), 12, "Expected 12 House / Bhāva KB articles");
        assert_eq!(all.first().unwrap().slug, "kb://houses/1");
        assert_eq!(all.last().unwrap().slug, "kb://houses/12");

        for n in 1..=12 {
            let art = get_knowledge_article(&format!("kb://houses/{n}"))
                .unwrap_or_else(|| panic!("Missing House {n} KB article"));
            assert_eq!(art.category, "houses");
            assert_eq!(art.traditions.len(), 5);
            assert!(
                art.factoids.iter().any(|f| f.tradition == "vedic")
                    && art.factoids.iter().any(|f| f.tradition == "hellenistic")
                    && art.factoids.iter().any(|f| f.tradition == "modern"),
                "House {n} should carry astronomy/hellenistic/medieval/vedic/modern lenses"
            );
        }

        // Canonical alias resolution across Sanskrit, Greek, ordinals, and deep links.
        assert_eq!(
            get_knowledge_article("kb://houses/tanu").unwrap().slug,
            "kb://houses/1"
        );
        assert_eq!(
            get_knowledge_article("kb://bhavas/tanu").unwrap().slug,
            "kb://houses/1"
        );
        assert_eq!(
            get_knowledge_article("kb://house/karma").unwrap().slug,
            "kb://houses/10"
        );
        assert_eq!(
            get_knowledge_article("kb://houses/horoskopos")
                .unwrap()
                .slug,
            "kb://houses/1"
        );
        assert_eq!(
            get_knowledge_article("parabola://v1/knowledge/houses/12th")
                .unwrap()
                .slug,
            "kb://houses/12"
        );
        assert_eq!(
            get_knowledge_article("kb://nakshatras/dhanishtha")
                .unwrap()
                .slug,
            "kb://nakshatras/dhanishta"
        );

        for alias in [
            "kb://vedic/panchanga",
            "kb://vedic/rahu-kaal",
            "kb://vedic/muhurta",
            "kb://vedic/vimshottari-dasha",
            "kb://vedic/nakshatras",
            "kb://vedic/tara-bala",
            "kb://vedic/gochar",
            "kb://vedic/ayanamsa",
            "kb://timing/zodiacal-releasing",
            "kb://timing/profections",
            "kb://timing/firdaria",
            "kb://timing/planetary-hours",
            "kb://timing/transits",
            "kb://motions/retrograde-planets",
            "kb://motions/lunar-phases",
            "kb://motions/eclipses",
            "kb://foundations/zodiac-systems",
            "kb://foundations/intro",
            "kb://charts/the-big-three",
            "kb://houses/angles",
            "kb://lots/part-of-fortune",
        ] {
            assert!(
                get_knowledge_article(alias).is_some(),
                "Expected KB alias {alias} to resolve cleanly"
            );
        }
    }
}
