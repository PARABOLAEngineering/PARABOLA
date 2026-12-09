//! Hidden Human Design knowledge articles (`kb://human-design/…`).
//!
//! Listed, searched and opened only when the user has unlocked the
//! `human_design` experiment; the entrance article
//! `kb://traditions/human-design` lives in `knowledge::ARTICLES` and is always
//! visible. All wording here is PARABOLA's own; hexagram names are the common
//! public-domain English renderings.

use std::sync::OnceLock;

use crate::knowledge_model::{KnowledgeArticle, ScienceFact};

pub const EXPERIMENT_ID: &str = "human_design";
pub const SLUG_PREFIX: &str = "kb://human-design/";
pub const ENTRANCE_SLUG: &str = "kb://traditions/human-design";

/// Gates in zodiacal order, the first starting at 2° Aquarius (302°).
const GATE_ORDER: [u8; 64] = [
    41, 19, 13, 49, 30, 55, 37, 63, 22, 36, 25, 17, 21, 51, 42, 3, 27, 24, 2, 23, 8, 20, 16, 35,
    45, 12, 15, 52, 39, 53, 62, 56, 31, 33, 7, 4, 29, 59, 40, 64, 47, 6, 46, 18, 48, 57, 32, 50,
    28, 44, 1, 43, 14, 34, 9, 5, 26, 11, 10, 58, 38, 54, 61, 60,
];
const FIRST_GATE_START_DEG: f64 = 302.0;
const GATE_WIDTH_DEG: f64 = 5.625;

const CENTRES: [(&str, &[u8]); 9] = [
    ("Head", &[64, 61, 63]),
    ("Ajna", &[47, 24, 4, 17, 43, 11]),
    ("Throat", &[62, 23, 56, 35, 12, 45, 33, 8, 31, 20, 16]),
    ("G", &[7, 1, 13, 25, 46, 2, 15, 10]),
    ("Heart", &[21, 40, 26, 51]),
    ("Sacral", &[5, 14, 29, 59, 9, 3, 42, 27, 34]),
    ("Solar Plexus", &[6, 37, 22, 36, 30, 55, 49]),
    ("Spleen", &[48, 57, 44, 50, 32, 28, 18]),
    ("Root", &[53, 60, 52, 19, 39, 41, 58, 38, 54]),
];

/// I Ching hexagram names, index = hexagram number − 1.
const HEXAGRAM_NAMES: [&str; 64] = [
    "The Creative",
    "The Receptive",
    "Difficulty at the Beginning",
    "Youthful Folly",
    "Waiting",
    "Conflict",
    "The Army",
    "Holding Together",
    "The Taming Power of the Small",
    "Treading",
    "Peace",
    "Standstill",
    "Fellowship with Men",
    "Possession in Great Measure",
    "Modesty",
    "Enthusiasm",
    "Following",
    "Work on What Has Been Spoiled",
    "Approach",
    "Contemplation",
    "Biting Through",
    "Grace",
    "Splitting Apart",
    "Return",
    "Innocence",
    "The Taming Power of the Great",
    "The Corners of the Mouth",
    "Preponderance of the Great",
    "The Abysmal",
    "The Clinging",
    "Influence",
    "Duration",
    "Retreat",
    "The Power of the Great",
    "Progress",
    "Darkening of the Light",
    "The Family",
    "Opposition",
    "Obstruction",
    "Deliverance",
    "Decrease",
    "Increase",
    "Break-through",
    "Coming to Meet",
    "Gathering Together",
    "Pushing Upward",
    "Oppression",
    "The Well",
    "Revolution",
    "The Caldron",
    "The Arousing",
    "Keeping Still",
    "Development",
    "The Marrying Maiden",
    "Abundance",
    "The Wanderer",
    "The Gentle",
    "The Joyous",
    "Dispersion",
    "Limitation",
    "Inner Truth",
    "Preponderance of the Small",
    "After Completion",
    "Before Completion",
];

const SIGNS: [&str; 12] = [
    "Aries",
    "Taurus",
    "Gemini",
    "Cancer",
    "Leo",
    "Virgo",
    "Libra",
    "Scorpio",
    "Sagittarius",
    "Capricorn",
    "Aquarius",
    "Pisces",
];

fn centre_of(gate: u8) -> &'static str {
    CENTRES
        .iter()
        .find(|(_, gates)| gates.contains(&gate))
        .map(|(name, _)| *name)
        .unwrap_or("?")
}

fn format_zodiac(lon: f64) -> String {
    let total_sec = (lon.rem_euclid(360.0) * 3600.0).round() as u32;
    let sign = (total_sec / (30 * 3600)) as usize % 12;
    let within = total_sec % (30 * 3600);
    format!(
        "{}°{:02}′{:02}″ {}",
        within / 3600,
        (within / 60) % 60,
        within % 60,
        SIGNS[sign]
    )
}

fn gates_table() -> String {
    let mut lines = vec!["Gate · I Ching hexagram · centre · tropical span starts at".to_string()];
    for (i, gate) in GATE_ORDER.iter().enumerate() {
        let start = FIRST_GATE_START_DEG + i as f64 * GATE_WIDTH_DEG;
        let glyph = char::from_u32(0x4DC0 + u32::from(*gate) - 1).unwrap_or(' ');
        lines.push(format!(
            "{gate} · {glyph} {gate} {} · {} · {}",
            HEXAGRAM_NAMES[usize::from(*gate) - 1],
            centre_of(*gate),
            format_zodiac(start)
        ));
    }
    lines.join("\n")
}

fn article(
    tail: &str,
    title: &str,
    subtitle: &str,
    astronomy: String,
    astrology: &str,
    keywords: &[&str],
    facts: &[(&str, &str)],
) -> KnowledgeArticle {
    let slug = format!("{SLUG_PREFIX}{tail}");
    KnowledgeArticle {
        deep_link_uri: format!("parabola://v1/knowledge/{}", slug.trim_start_matches("kb://")),
        slug,
        category: "traditions".to_string(),
        title: title.to_string(),
        subtitle: subtitle.to_string(),
        symbol: "⬡".to_string(),
        astronomy,
        astrology: astrology.to_string(),
        preparation_notes: "Human Design is a modern synthesis, not a traditional astrological technique. PARABOLA shows its rules without claiming they describe you.".to_string(),
        keywords: keywords.iter().map(|k| (*k).to_string()).collect(),
        related_slugs: vec![ENTRANCE_SLUG.to_string()],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: facts
            .iter()
            .map(|(l, v)| ScienceFact { label: (*l).to_string(), value: (*v).to_string() })
            .collect(),
        sources: Vec::new(),
        traditions: vec![EXPERIMENT_ID.to_string()],
        user_tags: Vec::new(),
        factoids: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
        expansion: None,
    }
}

fn build() -> Vec<KnowledgeArticle> {
    vec![
        article(
            "types",
            "Human Design: the five types",
            "Generator, Manifesting Generator, Projector, Manifestor, Reflector",
            "The type is not read from any single planet. It follows from which centres are defined and how they connect. Three tests decide it: is the Sacral centre defined; is any motor centre (Heart, Solar Plexus, Root or Sacral) joined to the Throat by a chain of defined channels; and is any centre defined at all.".to_string(),
            "Reflector: no centre is defined.\nManifestor: the Sacral is open and a motor (Heart, Solar Plexus or Root) reaches the Throat.\nGenerator: the Sacral is defined and no motor reaches the Throat.\nManifesting Generator: the Sacral is defined and a motor reaches the Throat.\nProjector: the Sacral is open, no motor reaches the Throat, and at least one centre is defined.\n\nThe system attaches a recommended way of making decisions and a characteristic frustration to each type. PARABOLA reports the label only; it does not tell you how to act.",
            &["human design", "type", "generator", "manifesting generator", "projector", "manifestor", "reflector"],
            &[("Inputs", "Defined centres and their connections"), ("Motors", "Heart • Solar Plexus • Root • Sacral")],
        ),
        article(
            "authority",
            "Human Design: inner authority",
            "Which defined centre the system treats as the decision-maker",
            "Authority is a fixed priority order over the defined centres. The first rule that matches wins.".to_string(),
            "1. Solar Plexus defined → Emotional.\n2. Otherwise Sacral defined → Sacral.\n3. Otherwise Spleen defined → Splenic.\n4. Otherwise Heart joined to the Throat → Ego Manifested; Heart joined to the G → Ego Projected.\n5. Otherwise G joined to the Throat → Self-Projected.\n6. Otherwise only Head, Ajna or Throat defined → Mental (no inner authority; the system calls it outer authority).\n7. No centre defined (Reflector) → Lunar, meaning the system asks a Reflector to wait through a full lunar cycle.\n\nThese are the system's own conventions, shown here as rules, not as guidance.",
            &["human design", "authority", "emotional", "sacral", "splenic", "ego", "self-projected", "mental", "lunar"],
            &[("Highest Priority", "Solar Plexus"), ("Reflector", "Lunar (≈ 29.5-day cycle)")],
        ),
        article(
            "centres",
            "Human Design: the nine centres",
            "Head, Ajna, Throat, G, Heart, Sacral, Solar Plexus, Spleen, Root",
            {
                let mut s = "The diagram, often called a bodygraph, places nine centres roughly where the seven chakras sit in Tantric diagrams, with the heart region split into the G centre and a small Heart centre and the navel region split into Sacral, Spleen and Solar Plexus. Each of the 64 gates belongs to exactly one centre:\n".to_string();
                for (name, gates) in CENTRES {
                    let list: Vec<String> = gates.iter().map(u8::to_string).collect();
                    s.push_str(&format!("\n{name}: {}", list.join(", ")));
                }
                s
            },
            "A centre is defined when at least one complete channel touches it; otherwise it is open (some authors call open centres with no active gate at all completely open). The system calls four centres motors (Heart, Sacral, Solar Plexus, Root), two pressure centres (Head, Root) and two awareness centres besides the Solar Plexus (Ajna, Spleen). The pairing with chakras and with the sephirot of the Tree of Life is the system's own construction, not part of those older traditions.",
            &["human design", "centres", "centers", "bodygraph", "sacral", "spleen", "solar plexus", "ajna", "throat"],
            &[("Centres", "9"), ("Gates per centre", "3 (Head) to 11 (Throat)")],
        ),
        article(
            "channels-and-definition",
            "Human Design: channels and definition",
            "36 fixed gate pairs, and how the defined centres group",
            "A channel is one of 36 fixed pairs of gates in different centres: 1-8, 2-14, 3-60, 4-63, 5-15, 6-59, 7-31, 9-52, 10-20, 10-34, 10-57, 11-56, 12-22, 13-33, 16-48, 17-62, 18-58, 19-49, 20-34, 20-57, 21-45, 23-43, 24-61, 25-51, 26-44, 27-50, 28-38, 29-46, 30-41, 32-54, 34-57, 35-36, 37-40, 39-55, 42-53, 47-64. A gate is active when any of the 26 positions (13 at birth, 13 at the design moment) falls inside it. A channel is defined when both of its gates are active, whether from the same moment or one from each.".to_string(),
            "Definition counts how many separate islands the defined centres form when joined by defined channels: None (Reflector), Single, Split (two islands), Triple Split or Quadruple Split. A gate active without its partner is sometimes called a hanging gate; PARABOLA draws it as half a channel.",
            &["human design", "channels", "definition", "split", "hanging gate", "gates"],
            &[("Channels", "36"), ("Activations", "26 (13 personality + 13 design)")],
        ),
        article(
            "profiles-and-lines",
            "Human Design: lines and profiles",
            "Six lines per gate; the profile pairs two Sun lines",
            "Each gate is split into six lines of 0.9375°, numbered 1 to 6 in zodiacal order, matching the six lines of an I Ching hexagram counted from the bottom. In the I Ching the lower three lines form the inner trigram and the upper three the outer one.".to_string(),
            "The profile is written as two numbers: the line of the Sun at birth (the personality) and the line of the Sun at the design moment. Only twelve combinations occur: 1/3, 1/4, 2/4, 2/5, 3/5, 3/6, 4/6, 4/1, 5/1, 5/2, 6/2, 6/3. The four gates of the Sun and Earth at both moments form the incarnation cross. Its angle follows the profile: 1/3 to 4/6 are called Right Angle, 4/1 alone Juxtaposition, and 5/1 to 6/3 Left Angle.",
            &["human design", "profile", "lines", "incarnation cross", "right angle", "left angle", "juxtaposition"],
            &[("Line width", "0.9375° (5.625° ÷ 6)"), ("Profiles", "12")],
        ),
        article(
            "gates",
            "Human Design: the 64 gates",
            "Each gate, its I Ching hexagram, its centre and where it starts in the tropical zodiac",
            gates_table(),
            "The system assigns the 64 hexagrams of the I Ching to equal arcs of the zodiac. The I Ching itself has no zodiac; this mapping was introduced with Human Design in 1987. The gate number is simply the hexagram number. Hexagram names here are common public-domain English renderings, not the system's own keynotes.",
            &["human design", "gates", "64 gates", "I Ching", "hexagram", "mandala"],
            &[("Gate width", "5.625° (360° ÷ 64)"), ("First gate", "Gate 41 at 2° Aquarius")],
        ),
        article(
            "design-moment",
            "Human Design: finding the design moment",
            "The instant the Sun was 88° of longitude short of its birth position",
            "PARABOLA searches backwards from the birth time for the moment when the Sun's apparent tropical longitude was exactly 88° less than at birth, using the same ephemeris as the rest of the app. Because the Sun's speed varies through the year (about 0.95° to 1.02° a day), the gap is not a fixed number of days: it runs from about 86 to 90 days, typically 88 to 89. The 13 positions taken at that moment are the design activations; those at birth are the personality activations.".to_string(),
            "The system says the design moment is when the body's form is set before birth. That is a claim of the system, not an observation from embryology. The 88° arc is a solar measure, not a fixed span of time.",
            &["human design", "design moment", "design", "88 degrees", "personality", "unconscious"],
            &[("Arc", "88° of solar longitude"), ("Typical gap", "≈ 86–90 days before birth")],
        ),
    ]
}

static ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

/// The hidden articles. Callers must gate on the `human_design` experiment.
pub fn articles() -> &'static [KnowledgeArticle] {
    ARTICLES.get_or_init(build)
}

pub fn is_hidden_slug(slug: &str) -> bool {
    slug.len() >= SLUG_PREFIX.len() && slug[..SLUG_PREFIX.len()].eq_ignore_ascii_case(SLUG_PREFIX)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gate_wheel_covers_each_gate_once_and_every_gate_has_a_centre() {
        let mut seen = GATE_ORDER.to_vec();
        seen.sort_unstable();
        assert_eq!(seen, (1..=64).collect::<Vec<u8>>());
        let mut in_centres: Vec<u8> = CENTRES
            .iter()
            .flat_map(|(_, g)| g.iter().copied())
            .collect();
        in_centres.sort_unstable();
        assert_eq!(in_centres, (1..=64).collect::<Vec<u8>>());
        let table = gates_table();
        assert!(
            table.contains("41 · ䷨ 41 Decrease · Root · 2°00′00″ Aquarius"),
            "{table}"
        );
        // The March equinox (0° Aries) falls inside gate 25.
        assert!(
            table.contains("25 · ䷘ 25 Innocence · G · 28°15′00″ Pisces"),
            "{table}"
        );
        assert!(
            table.contains("17 · ䷐ 17 Following · Ajna · 3°52′30″ Aries"),
            "{table}"
        );
        assert_eq!(articles().len(), 7);
        assert!(articles().iter().all(|a| is_hidden_slug(&a.slug)));
    }
}
