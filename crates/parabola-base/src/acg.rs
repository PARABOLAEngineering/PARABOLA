// src/astrocart.rs

//! Astrocartography core for PARABOLA (CLI-oriented).
//!
//! This module does not know about file formats or IO. It operates on an
//! abstract CityRecord trait so it can be fed by any location database
//! (SoA, mmap, etc).
//!
//! Geometry model:
//! - MC/IC: closeness measured as |hour angle - target|.
//!   -> H = LST - RA, target = 0 (MC) or π (IC)
//!   -> Orb (rad) = |wrapped(H - target)|
//!   -> Approx ground distance ≈ R * orb * cos(latitude)
//!
//! - ASC/DSC: closeness measured as |altitude| (planet above/below horizon).
//!   -> sin(alt) = sin φ sin δ + cos φ cos δ cos H
//!   -> Orb (rad) = |alt|
//!   -> Approx ground distance ≈ R * |alt|
//!
//! We also enforce branch:
//! - ASC: H in (-π, 0) → east of meridian (rising half)
//! - DSC: H in (0,  π) → west of meridian (setting half)

use std::collections::BTreeMap;
use std::f64::consts::{PI, TAU};

use serde::{Deserialize, Serialize};

/// Approx Earth radius in kilometers.
const EARTH_RADIUS_KM: f64 = 6371.0;

/// Which angular condition we are evaluating for the planet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlanetAngle {
    /// Culmination (planet on upper meridian).
    Mc,
    /// Anti-culmination (planet on lower meridian).
    Ic,
    /// Rising (planet on the eastern horizon).
    Asc,
    /// Setting (planet on the western horizon).
    Dsc,
}

/// Configuration for a single planet’s astrocartography solution.
#[derive(Debug, Clone, Copy)]
pub struct AcgConfig {
    /// Planet right ascension in **radians** (apparent, equatorial).
    pub ra_rad: f64,
    /// Planet declination in **radians** (apparent, equatorial).
    pub dec_rad: f64,
    /// Greenwich sidereal time in **radians** at the instant of interest.
    pub gst_rad: f64,
    /// Angle type (MC / IC / ASC / DSC).
    pub angle: PlanetAngle,
}

/// Minimal city interface the astrocart module needs.
/// Implement this for your internal city type.
pub trait CityRecord {
    /// City name (for display).
    fn name(&self) -> &str;

    /// Country code (e.g. "US", "AD").
    fn country_code(&self) -> &str;

    /// Admin1 code (e.g. "CA", "NY").
    fn admin1_code(&self) -> &str;

    /// Latitude in **degrees** (north positive).
    fn lat_deg(&self) -> f64;

    /// Longitude in **degrees** (east positive).
    fn lon_deg(&self) -> f64;

    /// Population (0 if unknown).
    fn population(&self) -> u32;
}

/// A hit: a city close to the chosen planetary angle.
#[derive(Debug)]
pub struct CityHit<C: CityRecord> {
    /// The city record.
    pub city: C,
    /// Orb (absolute angular difference) in **degrees**.
    ///
    /// - MC/IC: difference in hour angle to the ideal meridian position.
    /// - ASC/DSC: altitude difference from horizon.
    pub orb_deg: f64,
    /// Approximate ground distance in kilometers corresponding to this orb.
    ///
    /// - MC/IC: projected along parallel (east-west) at city latitude.
    /// - ASC/DSC: projected along meridian (north-south).
    pub distance_km: f64,
}

/// Country → list of city hits near the specified line.
///
/// Keys are country codes (e.g. "US", "AD") so you can present a top-level
/// menu of relevant countries, then let the user drill down into cities.
pub type CountryHits<C> = BTreeMap<String, Vec<CityHit<C>>>;

/// Main entry point:
///
/// Given:
/// - planetary config (RA/Dec/GST + angle),
/// - an iterator of cities,
/// - a maximum orb in degrees (e.g. 3.0),
///
/// return a map from country → ranked cities near the chosen line.
///
/// Ranking inside each country:
/// 1. smallest orb (closest to the line),
/// 2. largest population (if available).
pub fn find_acg_cities_by_country<C, I>(
    cfg: AcgConfig,
    cities: I,
    max_orb_deg: f64,
) -> CountryHits<C>
where
    C: CityRecord,
    I: IntoIterator<Item = C>,
{
    let max_orb_rad = max_orb_deg.to_radians();
    let mut buckets: CountryHits<C> = BTreeMap::new();

    for city in cities {
        if let Some((orb_rad, distance_km)) = orb_and_distance_for_city(cfg, &city) {
            if orb_rad <= max_orb_rad {
                let orb_deg = orb_rad.to_degrees();
                let cc = city.country_code().to_string();
                buckets.entry(cc).or_insert_with(Vec::new).push(CityHit {
                    city,
                    orb_deg,
                    distance_km,
                });
            }
        }
    }

    // Sort cities inside each country by orb, then by population desc.
    for hits in buckets.values_mut() {
        hits.sort_by(|a, b| {
            let ord_orb = a
                .orb_deg
                .partial_cmp(&b.orb_deg)
                .unwrap_or(std::cmp::Ordering::Equal);

            if ord_orb != std::cmp::Ordering::Equal {
                return ord_orb;
            }

            // If orb equal, prefer higher population.
            b.city.population().cmp(&a.city.population())
        });
    }

    buckets
}

/// Zero-allocation single-pass search for the single closest city along an ACG angle line.
pub fn find_best_acg_city<C, I>(
    cfg: AcgConfig,
    cities: I,
    max_orb_deg: f64,
) -> Option<CityHit<C>>
where
    C: CityRecord,
    I: IntoIterator<Item = C>,
{
    let max_orb_rad = max_orb_deg.to_radians();
    let mut best: Option<CityHit<C>> = None;
    for city in cities {
        if let Some((orb_rad, distance_km)) = orb_and_distance_for_city(cfg, &city) {
            if orb_rad <= max_orb_rad {
                let orb_deg = orb_rad.to_degrees();
                let better = match &best {
                    None => true,
                    Some(b) => {
                        orb_deg < b.orb_deg - 1e-12
                            || ((orb_deg - b.orb_deg).abs() <= 1e-12
                                && city.population() > b.city.population())
                    }
                };
                if better {
                    best = Some(CityHit {
                        city,
                        orb_deg,
                        distance_km,
                    });
                }
            }
        }
    }
    best
}

/// Compute orb (radians) and approximate ground distance (km) for a single city
/// relative to the selected planetary angle.
///
/// Returns `None` if the city cannot possibly satisfy the angle condition
/// (e.g. wrong hour-angle half for ASC vs DSC).
fn orb_and_distance_for_city<C: CityRecord>(cfg: AcgConfig, city: &C) -> Option<(f64, f64)> {
    let lat_deg = city.lat_deg();
    let lon_deg = city.lon_deg();

    let lat_rad = lat_deg.to_radians();
    let lon_rad = lon_deg.to_radians();

    // Local sidereal time and hour angle.
    let lst = wrap_0_to_2pi(cfg.gst_rad + lon_rad);
    let h = wrap_minus_pi_to_pi(lst - cfg.ra_rad);

    match cfg.angle {
        PlanetAngle::Mc => {
            // MC: ideal H = 0
            let orb = h.abs();
            // approximate horizontal ground distance along parallel at this latitude
            let distance = EARTH_RADIUS_KM * orb * lat_rad.cos().abs();
            Some((orb, distance))
        }
        PlanetAngle::Ic => {
            // IC: ideal H = π (or -π)
            let target = PI;
            let orb = angle_diff(h, target).abs();
            let distance = EARTH_RADIUS_KM * orb * lat_rad.cos().abs();
            Some((orb, distance))
        }
        PlanetAngle::Asc => {
            // Require eastern half (rising side): H in (-π, 0)
            if !(h > -PI && h < 0.0) {
                return None;
            }
            // altitude from spherical trig
            let alt = altitude_rad(lat_rad, cfg.dec_rad, h);
            let orb = alt.abs();
            let distance = EARTH_RADIUS_KM * orb;
            Some((orb, distance))
        }
        PlanetAngle::Dsc => {
            // Require western half (setting side): H in (0, π)
            if !(h > 0.0 && h < PI) {
                return None;
            }
            let alt = altitude_rad(lat_rad, cfg.dec_rad, h);
            let orb = alt.abs();
            let distance = EARTH_RADIUS_KM * orb;
            Some((orb, distance))
        }
    }
}

/// Wrap angle to [0, 2π).
fn wrap_0_to_2pi(x: f64) -> f64 {
    let mut v = x % TAU;
    if v < 0.0 {
        v += TAU;
    }
    v
}

/// Wrap angle to (-π, π].
fn wrap_minus_pi_to_pi(x: f64) -> f64 {
    let mut v = x % TAU;
    if v <= -PI {
        v += TAU;
    } else if v > PI {
        v -= TAU;
    }
    v
}

/// Smallest absolute difference between two angles (radians),
/// measured on the circle.
fn angle_diff(a: f64, b: f64) -> f64 {
    wrap_minus_pi_to_pi(a - b).abs()
}

/// Altitude of a body at given latitude and hour angle.
///
/// sin(alt) = sin φ sin δ + cos φ cos δ cos H
///
/// Returns altitude in **radians**.
fn altitude_rad(phi: f64, delta: f64, h: f64) -> f64 {
    let sin_alt = phi.sin() * delta.sin() + phi.cos() * delta.cos() * h.cos();
    // Clamp for numerical safety
    let sin_alt = sin_alt.max(-1.0).min(1.0);
    sin_alt.asin()
}

/// Spherical angular intersection (Paran) between two astrocartography curves.
///
/// In astrocartography, a crossing at `(lat, lon)` creates an active latitude
/// parallel (`lat`) where both bodies occupy the specified angles over a single
/// sidereal rotation.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgParan {
    pub planet_a: String,
    pub body_id_a: i32,
    pub angle_a: String,
    pub planet_b: String,
    pub body_id_b: i32,
    pub angle_b: String,
    pub lat: f64,
    pub lon: f64,
    pub nearest_city: String,
    pub nearest_country: String,
    pub nearest_city_lat: f64,
    pub nearest_city_lon: f64,
    pub distance_km: f64,
    pub major_cities: Vec<String>,
    pub summary: String,
    pub kb_slug: String,
}

/// Structured astrocartography explainer with Knowledgebase article stub.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgExplanation {
    pub topic: String,
    pub title: String,
    pub subtitle: String,
    pub astronomy: String,
    pub astrology: String,
    pub keywords: Vec<String>,
    pub kb_slug: String,
}

fn canonical_planet_slug(name: &str) -> &'static str {
    let lower = name.trim().to_ascii_lowercase();
    if lower.contains("sun") {
        "sun"
    } else if lower.contains("moon") {
        "moon"
    } else if lower.contains("mercury") {
        "mercury"
    } else if lower.contains("venus") {
        "venus"
    } else if lower.contains("mars") {
        "mars"
    } else if lower.contains("jupiter") {
        "jupiter"
    } else if lower.contains("saturn") {
        "saturn"
    } else if lower.contains("uranus") {
        "uranus"
    } else if lower.contains("neptune") {
        "neptune"
    } else if lower.contains("pluto") {
        "pluto"
    } else if lower.contains("node") {
        "north-node"
    } else if lower.contains("chiron") {
        "chiron"
    } else {
        "body"
    }
}

fn canonical_angle_code(angle: &str) -> &'static str {
    match angle.trim().to_ascii_uppercase().as_str() {
        "MC" | "MIDHEAVEN" => "MC",
        "IC" | "IMUM COELI" => "IC",
        "ASC" | "AC" | "ASCENDANT" => "ASC",
        "DSC" | "DC" | "DESCENDANT" => "DSC",
        _ => "MC",
    }
}

fn planet_archetype(slug: &str) -> (&'static str, &'static str, &'static [&'static str]) {
    match slug {
        "sun" => (
            "Solar Vitality & Identity",
            "Illuminates core vitality, creative authority, visibility, and sovereign self-expression.",
            &["Vitality", "Recognition", "Purpose", "Leadership"],
        ),
        "moon" => (
            "Lunar Memory, Safety & Rhythm",
            "Heightens emotional attunement, domestic belonging, bodily intuition, and ancestral roots.",
            &["Belonging", "Nurturing", "Intuition", "Home"],
        ),
        "mercury" => (
            "Mercurial Intellect & Exchange",
            "Accelerates study, speech, writing, commerce, curiosity, and nimble local networking.",
            &["Communication", "Writing", "Study", "Trade"],
        ),
        "venus" => (
            "Venusian Harmony, Art & Affection",
            "Draws beauty, romance, diplomacy, social ease, artistic patronage, and sensual enjoyment.",
            &["Romance", "Artistry", "Diplomacy", "Pleasure"],
        ),
        "mars" => (
            "Martial Drive, Courage & Friction",
            "Ignites initiative, physical vigor, decisive competition, courage, and sharp confrontations.",
            &["Initiative", "Drive", "Courage", "Competition"],
        ),
        "jupiter" => (
            "Jovian Abundance & Wisdom",
            "Expands optimism, teaching, publishing, generous alliances, travel, and timely opportunity.",
            &["Expansion", "Fortune", "Teaching", "Travel"],
        ),
        "saturn" => (
            "Saturnian Mastery, Structure & Duty",
            "Forges enduring discipline, architectural rigor, sobriety, accountability, and slow mastery.",
            &["Mastery", "Structure", "Endurance", "Authority"],
        ),
        "uranus" => (
            "Uranian Breakthrough & Awakening",
            "Disrupts stale routines with sudden insights, radical freedom, invention, and restlessness.",
            &["Breakthrough", "Freedom", "Invention", "Change"],
        ),
        "neptune" => (
            "Neptunian Imagination & Dissolution",
            "Opens mystical sensitivity, poetic dreamscapes, compassion, and porous personal boundaries.",
            &["Mysticism", "Compassion", "Dreaming", "Cinema"],
        ),
        "pluto" => (
            "Plutonian Depth, Power & Metamorphosis",
            "Exposes hidden power dynamics, taboo truths, psychological alchemy, and irreversible rebirth.",
            &["Transformation", "Power", "Depth", "Rebirth"],
        ),
        "north-node" => (
            "Nodal Destiny & Collective Pull",
            "Highlights unfamiliar growth edges, karmic milestones, and fateful encounters with the era.",
            &["Destiny", "Growth Edge", "Synchronicity", "Direction"],
        ),
        "chiron" => (
            "Chironic Wound & Mentorship",
            "Brings tender vulnerability into focus alongside hard-won wisdom, healing, and teaching.",
            &["Healing", "Vulnerability", "Mentorship", "Craft"],
        ),
        _ => (
            "Planetary Resonance",
            "Amplifies the natal principle of this celestial body along the local horizon or meridian.",
            &["Resonance", "Angularity", "Focus"],
        ),
    }
}

fn angle_astronomy_and_arena(angle: &str) -> (&'static str, &'static str, &'static str) {
    match canonical_angle_code(angle) {
        "MC" => (
            "Midheaven (MC)",
            "Upper culmination meridian where the body crosses due south (or due north) at maximum altitude for that longitude (hour angle H = 0°).",
            "Public vocation, reputation, worldly ambition, external recognition, and life direction.",
        ),
        "IC" => (
            "Imum Coeli (IC)",
            "Lower culmination anti-meridian opposite the Midheaven (hour angle H = 180°), marking midnight transit beneath the Earth.",
            "Private sanctuary, home, family lineage, psychological foundations, and inner restoration.",
        ),
        "ASC" => (
            "Ascendant (ASC)",
            "Diurnal eastern horizon curve (altitude = 0°, sin H < 0) where the celestial body is physically ascending above the local horizon.",
            "Immediate embodiment, first impressions, physical vitality, solo initiative, and direct outlook.",
        ),
        _ => (
            "Descendant (DSC)",
            "Diurnal western horizon curve (altitude = 0°, sin H > 0) where the celestial body is actively setting below the local western horizon.",
            "One-to-one partnerships, lovers, collaborators, projection, clients, and open negotiations.",
        ),
    }
}

fn line_specific_synthesis(slug: &str, angle: &str) -> Option<(&'static str, &'static str)> {
    match (slug, angle) {
        ("sun", "MC") => Some(("Solar Peak & Public Calling", "Places you center-stage professionally; leadership, awards, and unmistakable identity thrive here.")),
        ("sun", "IC") => Some(("Radiance of Home & Heritage", "Strengthens confidence from the inside out; a warm place to build a homestead or trace roots.")),
        ("sun", "ASC") => Some(("Vital Presence & Authentic Start", "Boosts physical charisma and clear self-determination; others immediately register your presence.")),
        ("sun", "DSC") => Some(("Shining Through Allies & Partners", "Attracts luminous, strong-willed partners and vibrant public mirror relationships.")),
        ("moon", "MC") => Some(("Public Caretaker & Emotional Echo", "Connects vocation with public mood, hospitality, caregiving, or deeply felt creative work.")),
        ("moon", "IC") => Some(("Heartland & Deep Belonging", "Classic nesting line; heightens nostalgia, domestic comfort, and intuitive security.")),
        ("moon", "ASC") => Some(("Empathy on the Sleeve", "Makes feelings visible in demeanor; sharpens gut instincts, mood sensitivity, and receptivity.")),
        ("moon", "DSC") => Some(("Bonding Through Intimacy & Care", "Draws nurturing or fluctuating partnerships built on emotional closeness and shared domestic life.")),
        ("mercury", "MC") => Some(("Voice, Letters & Intellectual Craft", "Ideal for journalism, teaching, software architecture, speeches, and visible analytical reputation.")),
        ("mercury", "IC") => Some(("Thoughtful Study & Family Dialogue", "Turns private life into a library or workshop; active local errands and reflective journaling.")),
        ("mercury", "ASC") => Some(("Quick Wit & Agile Perception", "Accelerates learning, languages, conversations, and restlessness for new ideas.")),
        ("mercury", "DSC") => Some(("Dialogue, Contracts & Clever Mirrors", "Attracts talkative collaborators, students, editors, and lively intellectual sparring.")),
        ("venus", "MC") => Some(("Grace, Taste & Social Applause", "Smooths career ascent via charm, aesthetics, design, music, diplomacy, and likability.")),
        ("venus", "IC") => Some(("Sanctuary of Beauty & Ease", "Favors beautifying home spaces, serene domestic affection, and unhurried enjoyment.")),
        ("venus", "ASC") => Some(("Magnetism, Charm & Aesthetics", "Refines personal style and draws warm welcomes, romance, and artistic appreciation.")),
        ("venus", "DSC") => Some(("Partnership Sweetness & Harmony", "Prime line for romance, marriage, collaborative art, and mutually gracious agreements.")),
        ("mars", "MC") => Some(("Bold Ambition & Competitive Edge", "Propels decisive career breakthroughs and physical stamina; watch for impatience with superiors.")),
        ("mars", "IC") => Some(("Restless Foundations & Assertion", "Stirs fierce protective instincts, renovations, or heat in domestic spaces; requires active outlet.")),
        ("mars", "ASC") => Some(("Warrior Vitality & First Strike", "Fuels athletics, courage, solo entrepreneurship, and direct confrontation without hesitation.")),
        ("mars", "DSC") => Some(("Passion, Sparring & Sparks", "Magnifies sexual magnetism and fierce rivals alike; relationships demand honesty and clear boundaries.")),
        ("jupiter", "MC") => Some(("Good Fortune & Expansive Standing", "Traditional success line for prestige, publishing, broad patronage, law, and generous mentors.")),
        ("jupiter", "IC") => Some(("Abundant Hearth & Spacious Roots", "Supports spacious homes, family luck, optimism in private life, and welcoming hospitality.")),
        ("jupiter", "ASC") => Some(("Big Horizons & Cheerful Buoyancy", "Broadens worldview, confidence, physical vigor, and fortunate timing on new ventures.")),
        ("jupiter", "DSC") => Some(("Generous Allies & Fortunate Unions", "Brings optimistic mentors, beneficial partners, international ties, and shared growth.")),
        ("saturn", "MC") => Some(("Gravitas, Responsibility & Legacy", "Rewards rigorous effort with lasting stature, though shortcuts are tested; demanding career focus.")),
        ("saturn", "IC") => Some(("Anchor, Solitude & Foundation Stone", "Calls for serious domestic duty, mature pacing, and laying durable long-term roots.")),
        ("saturn", "ASC") => Some(("Stoic Self-Discipline & Craft", "Heightens self-reliance, realism, and austere poise; loneliness lifts when dedicated to craft.")),
        ("saturn", "DSC") => Some(("Tested Commitments & Loyal Bonds", "Filters relationships toward enduring maturity, formal contracts, and sober mutual duty.")),
        ("uranus", "MC") => Some(("Sudden Pivot & Rebel Genius", "Sparks unconventional career reinventions, tech innovation, and refusal of rigid hierarchies.")),
        ("uranus", "IC") => Some(("Unsettled Roots & Electric Home", "Frequent moves, unconventional household setups, or liberating breaks from family patterns.")),
        ("uranus", "ASC") => Some(("Radical Originality & Quicksilver", "Magnetizes eccentric circles, abrupt awakenings, and fierce allegiance to personal autonomy.")),
        ("uranus", "DSC") => Some(("Lightning Attraction & Open Ties", "Draws brilliant, unpredictable companions who resist conventional script and demand space.")),
        ("neptune", "MC") => Some(("Visionary Aura & Calling Beyond Ego", "Supports film, music, philanthropy, and spiritual leadership; clarify practical agreements carefully.")),
        ("neptune", "IC") => Some(("Mystic Retreat Near Water", "Draws near coastlines, studios, or quiet contemplation; guard against domestic escapism.")),
        ("neptune", "ASC") => Some(("Porous Sensitivity & Poetic Haze", "Deepens imagination, glamour, and subtle empathy; prioritize grounding habits and sleep.")),
        ("neptune", "DSC") => Some(("Soulful Devotion & Idealization", "Creates enchanting or elusive bonds; discern genuine empathy from rose-tinted projection.")),
        ("pluto", "MC") => Some(("Uncompromising Power & Reinvention", "Confronts authority structures directly; fuels deep research, crisis leadership, and total reinvention.")),
        ("pluto", "IC") => Some(("Excavation of Roots & Deep Regeneration", "Stirs intense psychological clearing around home, ancestry, and hidden emotional bedrock.")),
        ("pluto", "ASC") => Some(("Magnetic Intensity & Rebirth", "Strips away superficial personas; demands total authenticity and personal transformation.")),
        ("pluto", "DSC") => Some(("Fateful Bonds & Power Mirrors", "Attracts transformative, intense relationships that reveal shadow and demand mutual honesty.")),
        ("north-node", "MC") => Some(("Vocation Aligned with the Future", "Opens timely public doors where personal gifts meet collective cultural currents.")),
        ("north-node", "IC") => Some(("Karmic Homecoming & Lineage Growth", "Reshapes private foundations toward the life path you are growing into.")),
        ("north-node", "ASC") => Some(("Magnetic Synchronicities in Person", "Serendipitous meetings and physical presence keep nudging you forward onto your path.")),
        ("north-node", "DSC") => Some(("Fateful Encounters & Key Allies", "Significant partners and teachers tend to appear right when your path turns a corner.")),
        ("chiron", "MC") => Some(("Wounded Healer in Public Service", "Transforms personal struggle into respected mentorship, holistic craft, or advocacy.")),
        ("chiron", "IC") => Some(("Tender Sanctuary & Ancestral Repair", "Surfaces early vulnerabilities so old foundations can mend cleanly.")),
        ("chiron", "ASC") => Some(("Authentic Vulnerability & Teaching Presence", "Invites honesty about imperfection; people trust your grounded, unmasked humanity.")),
        ("chiron", "DSC") => Some(("Mutual Healing Through Relationship", "Partnerships act as sensitive mirrors for old wounds and compassionate growth.")),
        _ => None,
    }
}

fn format_lat_short(lat: f64) -> String {
    let hemi = if lat >= 0.0 { "N" } else { "S" };
    format!("{:.2}°{}", lat.abs(), hemi)
}

/// Produce an astronomical and astrological explainer for any ACG feature,
/// including canonical Knowledgebase link stubs (`kb://acg/...`).
pub fn explain_acg_feature(
    topic: &str,
    planet_a: Option<&str>,
    angle_a: Option<&str>,
    planet_b: Option<&str>,
    angle_b: Option<&str>,
    lat_deg: Option<f64>,
) -> AcgExplanation {
    let topic_lower = topic.trim().to_ascii_lowercase();
    match topic_lower.as_str() {
        "paran" | "crossing" => {
            let pa = planet_a.unwrap_or("Sun").trim();
            let aa = canonical_angle_code(angle_a.unwrap_or("MC"));
            let pb = planet_b.unwrap_or("Jupiter").trim();
            let ab = canonical_angle_code(angle_b.unwrap_or("ASC"));
            let slug_a = canonical_planet_slug(pa);
            let slug_b = canonical_planet_slug(pb);
            let (_, _, kw_a) = planet_archetype(slug_a);
            let (_, _, kw_b) = planet_archetype(slug_b);
            let (_, astro_a, arena_a) = angle_astronomy_and_arena(aa);
            let (_, astro_b, arena_b) = angle_astronomy_and_arena(ab);
            let lat_txt = lat_deg
                .map(format_lat_short)
                .unwrap_or_else(|| "the crossing latitude".to_string());
            let mut keywords: Vec<String> = kw_a.iter().take(2).map(|s| (*s).to_string()).collect();
            keywords.extend(kw_b.iter().take(2).map(|s| (*s).to_string()));
            keywords.push("Latitude Band".to_string());

            AcgExplanation {
                topic: "paran".to_string(),
                title: format!("{pa} {aa} × {pb} {ab} Paran"),
                subtitle: format!("Crossing along {lat_txt} — Diurnal Latitude Resonance"),
                astronomy: format!(
                    "At {lat_txt}, the two curves intersect because {pa} occupies {aa} ({astro_a}) at the same sidereal moment that {pb} occupies {ab} ({astro_b}). Because Earth rotates along constant latitude parallels every sidereal day, every city near {lat_txt} shares this angular pairing."
                ),
                astrology: format!(
                    "Blends {pa} expressed through {arena_a} directly with {pb} expressed through {arena_b}. Expect this synthesis to remain subtly active anywhere within ±2° of {lat_txt}, peaking closest to exact longitudinal intersections."
                ),
                keywords,
                kb_slug: "kb://acg/concepts/parans".to_string(),
            }
        }
        "zenith" | "nadir" => {
            let pa = planet_a.unwrap_or("Sun").trim();
            let slug = canonical_planet_slug(pa);
            let is_nadir = topic_lower == "nadir";
            let angle = if is_nadir { "IC" } else { "MC" };
            let (arch_title, arch_desc, kws) = planet_archetype(slug);
            let lat_txt = lat_deg.map(format_lat_short).unwrap_or_default();
            AcgExplanation {
                topic: topic_lower.clone(),
                title: if is_nadir {
                    format!("{pa} Nadir Point (IC Anti-Zenith)")
                } else {
                    format!("{pa} Zenith Point (Sub-Planetary Peak)")
                },
                subtitle: if lat_txt.is_empty() {
                    arch_title.to_string()
                } else {
                    format!("{arch_title} • {lat_txt}")
                },
                astronomy: if is_nadir {
                    format!(
                        "Located along the {pa} {angle} meridian at latitude −δ, directly antipodal to the sub-planetary zenith where the body is 90° beneath the local horizon."
                    )
                } else {
                    format!(
                        "Located along the {pa} {angle} meridian at latitude equal to the body's declination (δ), where {pa} passes straight overhead at 90° altitude."
                    )
                },
                astrology: format!(
                    "{arch_desc} The {kind} acts as the focal concentration of the {pa} {angle} line within ~70–250 miles.",
                    kind = if is_nadir { "nadir" } else { "zenith" }
                ),
                keywords: kws.iter().map(|s| (*s).to_string()).collect(),
                kb_slug: format!("kb://acg/concepts/{topic_lower}"),
            }
        }
        "concept" => {
            let key = planet_a.or(angle_a).unwrap_or("parans").trim().to_ascii_lowercase();
            match key.as_str() {
                "mc" | "midheaven" => AcgExplanation {
                    topic: "concept".to_string(),
                    title: "Midheaven (MC) Lines".to_string(),
                    subtitle: "Constant-Longitude Meridian of Upper Culmination".to_string(),
                    astronomy: "A true north-south meridian at longitude λ = α − GST where the body attains highest altitude in the sky (hour angle H = 0°).".to_string(),
                    astrology: "Governs career, visible reputation, authority, public voice, and long-term worldly direction.".to_string(),
                    keywords: vec!["Meridian".into(), "Career".into(), "Visibility".into()],
                    kb_slug: "kb://acg/concepts/mc-line".to_string(),
                },
                "ic" => AcgExplanation {
                    topic: "concept".to_string(),
                    title: "Imum Coeli (IC) Lines".to_string(),
                    subtitle: "Constant-Longitude Meridian of Lower Culmination".to_string(),
                    astronomy: "A true north-south meridian exactly 180° opposite the MC (H = 180°) where the body transits deepest beneath the horizon.".to_string(),
                    astrology: "Governs home, private roots, emotional bedrock, real estate, and ancestral inheritance.".to_string(),
                    keywords: vec!["Meridian".into(), "Home".into(), "Roots".into()],
                    kb_slug: "kb://acg/concepts/ic-line".to_string(),
                },
                "asc" => AcgExplanation {
                    topic: "concept".to_string(),
                    title: "Ascendant (ASC) Horizon Curves".to_string(),
                    subtitle: "Eastern Horizon Rising Great-Circle Arc".to_string(),
                    astronomy: "Half of the true celestial horizon great circle (altitude = 0°, sin H < 0) curving with declination between latitudes ±(90° − |δ|).".to_string(),
                    astrology: "Colors your immediate presence, health, outlook, and how you actively initiate life experiences here.".to_string(),
                    keywords: vec!["Horizon".into(), "Rising".into(), "Identity".into()],
                    kb_slug: "kb://acg/concepts/asc-line".to_string(),
                },
                "dsc" => AcgExplanation {
                    topic: "concept".to_string(),
                    title: "Descendant (DSC) Horizon Curves".to_string(),
                    subtitle: "Western Horizon Setting Great-Circle Arc".to_string(),
                    astronomy: "Western half of the true horizon great circle (altitude = 0°, sin H > 0) where the celestial body dips beneath the horizon.".to_string(),
                    astrology: "Highlights relationship patterns, magnetic counterparts, partnerships, and what you draw through others.".to_string(),
                    keywords: vec!["Horizon".into(), "Setting".into(), "Partnership".into()],
                    kb_slug: "kb://acg/concepts/dsc-line".to_string(),
                },
                "orb" => AcgExplanation {
                    topic: "concept".to_string(),
                    title: "Angular Orb (Distance Threshold)".to_string(),
                    subtitle: "Spherical Proximity to an Astrocartography Curve".to_string(),
                    astronomy: "Measured in degrees of great-circle arc (~111 km per degree) between a city and its nearest Meridian or Horizon curve.".to_string(),
                    astrology: "Orbs under 2° (~220 km) are intensely felt; orbs up to 5° remain noticeable, especially when reinforced by Parans.".to_string(),
                    keywords: vec!["Orb".into(), "1° ≈ 111 km".into(), "Intensity".into()],
                    kb_slug: "kb://acg/concepts/orb".to_string(),
                },
                _ => AcgExplanation {
                    topic: "concept".to_string(),
                    title: "Parans & Latitude Bands".to_string(),
                    subtitle: "Simultaneous Angularity Across an Entire Parallel".to_string(),
                    astronomy: "Named from Greek paranatellonta ('rising together'): where any two ACG curves intersect on the globe, Earth's rotation carries every city near that latitude through both angular triggers once per sidereal day.".to_string(),
                    astrology: "While vertical MC/IC/ASC/DSC lines act along local corridors (~1°–5° wide), Parans color an entire east-west latitude belt by fusing two planetary archetypes.".to_string(),
                    keywords: vec!["Paranatellonta".into(), "Crossings".into(), "Latitude Belt".into()],
                    kb_slug: "kb://acg/concepts/parans".to_string(),
                },
            }
        }
        _ => {
            let pa = planet_a.unwrap_or("Sun").trim();
            let angle = canonical_angle_code(angle_a.unwrap_or("MC"));
            let slug = canonical_planet_slug(pa);
            let (arch_title, arch_desc, kws) = planet_archetype(slug);
            let (angle_name, astro_geom, arena) = angle_astronomy_and_arena(angle);
            let (sub, synthesis) = line_specific_synthesis(slug, angle)
                .map(|(s, d)| (s.to_string(), d.to_string()))
                .unwrap_or_else(|| (arch_title.to_string(), format!("{arch_desc} Focuses on {arena}")));

            AcgExplanation {
                topic: "line".to_string(),
                title: format!("{pa} {angle} ({angle_name})"),
                subtitle: sub,
                astronomy: astro_geom.to_string(),
                astrology: format!("{synthesis} Arena: {arena}"),
                keywords: kws.iter().map(|s| (*s).to_string()).collect(),
                kb_slug: format!("kb://acg/lines/{slug}-{}", angle.to_ascii_lowercase()),
            }
        }
    }
}
