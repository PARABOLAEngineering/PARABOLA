//! Tarot correspondences (`kb://tarot/…`): an *adjacent system* lens.
//!
//! Listed only when the user turns the `tarot` lens on; the entrance article
//! `kb://traditions/tarot` lives in `knowledge::ARTICLES` and is always visible.
//! The scheme is the Hermetic Order of the Golden Dawn's (*Book T*, 1880s–1890s),
//! which the Rider–Waite–Smith (1909) and Thoth decks and most modern books, Chang &
//! Meleen's *Tarot Deciphered* among them, follow. Card titles are the public-domain
//! Golden Dawn ones; all other wording is PARABOLA's own.

use std::sync::OnceLock;

use crate::knowledge_model::{KnowledgeArticle, ScienceFact, TraditionFactoid};

pub const EXPERIMENT_ID: &str = "tarot";
pub const SLUG_PREFIX: &str = "kb://tarot/";
pub const ENTRANCE_SLUG: &str = "kb://traditions/tarot";

const SIGNS: [&str; 12] = [
    "Aries", "Taurus", "Gemini", "Cancer", "Leo", "Virgo", "Libra", "Scorpio", "Sagittarius",
    "Capricorn", "Aquarius", "Pisces",
];

/// Chaldean face lords from 0° Aries, repeating every seven decans; the Golden Dawn
/// gives each numbered minor card (2–10) the face lord of its decan.
const FACE_ORDER: [&str; 7] = ["Mars", "Sun", "Venus", "Mercury", "Moon", "Saturn", "Jupiter"];

/// (card, Hebrew letter, Golden Dawn attribution, modern planet some authors add).
const MAJORS: [(&str, &str, &str, &str); 22] = [
    ("0 The Fool", "Aleph", "Air", "Uranus"),
    ("I The Magician", "Beth", "Mercury", ""),
    ("II The High Priestess", "Gimel", "Moon", ""),
    ("III The Empress", "Daleth", "Venus", ""),
    ("IV The Emperor", "Heh", "Aries", ""),
    ("V The Hierophant", "Vav", "Taurus", ""),
    ("VI The Lovers", "Zayin", "Gemini", ""),
    ("VII The Chariot", "Cheth", "Cancer", ""),
    ("VIII Strength (XI in the Golden Dawn and Thoth order)", "Teth", "Leo", ""),
    ("IX The Hermit", "Yod", "Virgo", ""),
    ("X Wheel of Fortune", "Kaph", "Jupiter", ""),
    ("XI Justice (VIII in the Golden Dawn and Thoth order)", "Lamed", "Libra", ""),
    ("XII The Hanged Man", "Mem", "Water", "Neptune"),
    ("XIII Death", "Nun", "Scorpio", ""),
    ("XIV Temperance", "Samekh", "Sagittarius", ""),
    ("XV The Devil", "Ayin", "Capricorn", ""),
    ("XVI The Tower", "Peh", "Mars", ""),
    ("XVII The Star", "Tzaddi", "Aquarius", ""),
    ("XVIII The Moon", "Qoph", "Pisces", ""),
    ("XIX The Sun", "Resh", "Sun", ""),
    ("XX Judgement", "Shin", "Fire (and Spirit)", "Pluto"),
    ("XXI The World", "Tav", "Saturn (and Earth)", ""),
];

/// Suit, element, its signs in cardinal–fixed–mutable order, Golden Dawn titles 2–10.
const SUITS: [(&str, &str, [usize; 3], [&str; 9]); 4] = [
    ("Wands", "Fire", [0, 4, 8], [
        "Dominion", "Established Strength", "Perfected Work", "Strife", "Victory", "Valour",
        "Swiftness", "Great Strength", "Oppression",
    ]),
    ("Cups", "Water", [3, 7, 11], [
        "Love", "Abundance", "Blended Pleasure", "Loss in Pleasure", "Pleasure",
        "Illusionary Success", "Abandoned Success", "Material Happiness", "Perfected Success",
    ]),
    ("Swords", "Air", [6, 10, 2], [
        "Peace Restored", "Sorrow", "Rest from Strife", "Defeat", "Earned Success",
        "Unstable Effort", "Shortened Force", "Despair and Cruelty", "Ruin",
    ]),
    ("Pentacles", "Earth", [9, 1, 5], [
        "Harmonious Change", "Material Works", "Earthly Power", "Material Trouble",
        "Material Success", "Success Unfulfilled", "Prudence", "Material Gain", "Wealth",
    ]),
];

const NUMBER_WORDS: [&str; 9] = ["Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"];

/// The minor card of a decan (sign 0–11, decan 0–2): (card, Golden Dawn title, face lord).
pub fn decan_card(sign: usize, decan: usize) -> (String, &'static str, &'static str) {
    let (suit, _, signs, titles) = SUITS
        .iter()
        .find(|s| s.2.contains(&sign))
        .expect("every sign belongs to one suit");
    let modality = signs.iter().position(|&s| s == sign).unwrap_or(0);
    let n = modality * 3 + decan; // 0 → Two … 8 → Ten
    let lord = FACE_ORDER[(sign * 3 + decan) % 7];
    (format!("{} of {suit}", NUMBER_WORDS[n]), titles[n], lord)
}

fn ordinal(d: usize) -> &'static str {
    ["I", "II", "III"][d]
}

fn article(
    tail: &str,
    title: &str,
    subtitle: &str,
    body: String,
    reading: &str,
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
        symbol: "🂠".to_string(),
        astronomy: body,
        astrology: reading.to_string(),
        preparation_notes: "Tarot is an adjacent system, not an astrological technique. PARABOLA lists the Golden Dawn correspondences so you can cross-reference them; it does not draw cards or interpret spreads.".to_string(),
        keywords: keywords.iter().map(|k| (*k).to_string()).collect(),
        related_slugs: vec![ENTRANCE_SLUG.to_string(), "kb://traditions/decans-faces".to_string()],
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: facts
            .iter()
            .map(|(l, v)| ScienceFact { label: (*l).to_string(), value: (*v).to_string() })
            .collect(),
        sources: vec![
            "Hermetic Order of the Golden Dawn — Book T (c. 1888–1893)".to_string(),
            "A. E. Waite — The Pictorial Key to the Tarot (1910)".to_string(),
            "T. Susan Chang & M. M. Meleen — Tarot Deciphered (2021)".to_string(),
        ],
        traditions: vec![EXPERIMENT_ID.to_string()],
        user_tags: Vec::new(),
        factoids: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
        expansion: None,
    }
}

fn majors_table() -> String {
    let mut lines = vec!["Card · Hebrew letter · Golden Dawn attribution".to_string()];
    for (card, letter, attr, modern) in MAJORS {
        let extra = if modern.is_empty() { String::new() } else { format!(" (modern authors often add {modern})") };
        lines.push(format!("{card} · {letter} · {attr}{extra}"));
    }
    lines.join("\n")
}

fn minors_table() -> String {
    let mut lines = vec!["Decan · card · Golden Dawn title · face lord".to_string()];
    for sign in 0..12 {
        for d in 0..3 {
            let (card, title, lord) = decan_card(sign, d);
            lines.push(format!(
                "{} {} ({}°–{}°) · {card} · Lord of {title} · {lord} in {}",
                SIGNS[sign],
                ordinal(d),
                d * 10,
                d * 10 + 10,
                SIGNS[sign]
            ));
        }
    }
    lines.join("\n")
}

fn courts_text() -> String {
    let mut s = "Aces stand for the raw element of their suit (Wands Fire, Cups Water, Swords Air, Pentacles Earth) and are given no zodiac span. Each suit's four court cards are the four elements within that element. Three of them each cover 30° of the zodiac, from 20° of one sign to 20° of the next, so a court card straddles two signs; the fourth (Page, called Princess in the Golden Dawn) is given a quarter of the sky instead.\n".to_string();
    // Knight ↔ the element's mutable sign, Queen ↔ cardinal, King ↔ fixed, each starting
    // at 20° of the sign before.
    for (suit, element, signs, _) in SUITS {
        s.push_str(&format!("\n{suit} ({element}):"));
        for (card, gd, sub, idx) in [
            ("Knight", "King", "Fire", signs[2]),
            ("Queen", "Queen", "Water", signs[0]),
            ("King", "Prince", "Air", signs[1]),
        ] {
            let prev = (idx + 11) % 12;
            s.push_str(&format!(
                "\n  {card} of {suit} (Golden Dawn {gd}) · {sub} of {element} · 20° {} – 20° {}",
                SIGNS[prev], SIGNS[idx]
            ));
        }
        s.push_str(&format!("\n  Page of {suit} (Golden Dawn Princess) · Earth of {element} · a quadrant of the sky"));
    }
    s
}

fn build() -> Vec<KnowledgeArticle> {
    vec![
        article(
            "major-arcana",
            "Tarot: the Major Arcana and their astrology",
            "22 trumps, 22 Hebrew letters: three elements, seven planets, twelve signs",
            majors_table(),
            "The Golden Dawn matched the 22 trumps to the 22 letters of the Hebrew alphabet and used the Sefer Yetzirah's division of those letters: three 'mother' letters for the elements Air, Water and Fire, seven 'double' letters for the seven classical planets, and twelve 'simple' letters for the signs. Waite's 1909 deck swapped Strength and Justice so that Strength (Leo) follows the Chariot (Cancer) in zodiacal order; the Golden Dawn and Crowley's Thoth deck keep the older numbering. Crowley also swapped the letters of the Emperor and the Star, which does not change their signs. The modern planets (Uranus, Neptune, Pluto) are later additions to the three elemental trumps and are not part of the Golden Dawn scheme.",
            &["tarot", "major arcana", "trumps", "Hebrew letters", "Golden Dawn", "Sefer Yetzirah", "Fool", "Magician", "High Priestess", "Empress", "Emperor", "Hierophant", "Lovers", "Chariot", "Strength", "Hermit", "Wheel of Fortune", "Justice", "Hanged Man", "Death", "Temperance", "Devil", "Tower", "Star", "Moon", "Sun", "Judgement", "World"],
            &[("Trumps", "22"), ("Elements · planets · signs", "3 · 7 · 12")],
        ),
        article(
            "minor-arcana-decans",
            "Tarot: the 36 decans and the numbered cards",
            "Twos to Tens of each suit, one per ten-degree face",
            minors_table(),
            "Each suit belongs to an element, and its nine numbered cards from Two to Ten cover that element's three signs in cardinal, fixed and mutable order: the Twos, Threes and Fours fall in the cardinal sign, the Fives, Sixes and Sevens in the fixed sign, and the Eights, Nines and Tens in the mutable sign. The planet attached to each card is the Chaldean face lord of its decan, the same lord PARABOLA shows for faces, so the Two of Wands is Mars in Aries and the Ten of Pentacles is Mercury in Virgo. The titles ('Lord of Dominion' and so on) are those of the Golden Dawn's Book T.",
            &["tarot", "minor arcana", "decans", "faces", "pips", "numbered cards", "Wands", "Cups", "Swords", "Pentacles", "Disks", "Golden Dawn titles"],
            &[("Decans", "36 × 10°"), ("First card", "Two of Wands · Mars in Aries"), ("Last card", "Ten of Cups · Mars in Pisces")],
        ),
        article(
            "aces-and-courts",
            "Tarot: Aces and court cards",
            "The elements within the elements, and the spans the courts cover",
            courts_text(),
            "Court-card names differ between decks. In the Golden Dawn the mounted figure is the King, the enthroned male figure the Prince, and the youngest the Princess; Waite's deck calls them Knight, King and Page, and the table above uses Waite's names with the Golden Dawn ones in brackets. Because each court card begins at 20° of a sign, every court card spans the last decan of one sign and the first two of the next.",
            &["tarot", "court cards", "Aces", "Kings", "Queens", "Knights", "Pages", "Princes", "Princesses", "elements"],
            &[("Courts", "16"), ("Span", "30°, from 20° to 20°")],
        ),
    ]
}

static ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

/// The hidden articles. Callers must gate on the `tarot` lens.
pub fn articles() -> &'static [KnowledgeArticle] {
    ARTICLES.get_or_init(build)
}

pub fn is_hidden_slug(slug: &str) -> bool {
    slug.len() >= SLUG_PREFIX.len() && slug[..SLUG_PREFIX.len()].eq_ignore_ascii_case(SLUG_PREFIX)
}

fn factoid(slug_tail: &str, term: &str, text: String) -> TraditionFactoid {
    TraditionFactoid {
        id: format!("tarot-{slug_tail}"),
        tradition: EXPERIMENT_ID.to_string(),
        term: term.to_string(),
        text,
        tags: vec!["tarot".to_string()],
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

/// The tarot card(s) that correspond to a built-in article (decans, signs, planets),
/// added to that article while the lens is on.
pub fn factoids_for(slug: &str) -> Vec<TraditionFactoid> {
    let s = slug.to_ascii_lowercase();
    if let Some(rest) = s.strip_prefix("kb://decans/") {
        let mut it = rest.rsplitn(2, '-');
        let (Some(d), Some(sign)) = (it.next(), it.next()) else { return Vec::new() };
        let Some(si) = SIGNS.iter().position(|n| n.eq_ignore_ascii_case(sign)) else { return Vec::new() };
        let Some(di) = d.parse::<usize>().ok().filter(|d| (1..=3).contains(d)) else { return Vec::new() };
        let (card, title, lord) = decan_card(si, di - 1);
        return vec![factoid(
            rest,
            &card,
            format!("{card}, 'Lord of {title}': {lord} in {} in the Golden Dawn scheme.", SIGNS[si]),
        )];
    }
    let key = s.strip_prefix("kb://signs/").or_else(|| s.strip_prefix("kb://bodies/"));
    let Some(name) = key else { return Vec::new() };
    MAJORS
        .iter()
        .filter(|(_, _, attr, modern)| {
            let first = attr.split(' ').next().unwrap_or("");
            first.eq_ignore_ascii_case(name) || modern.eq_ignore_ascii_case(name)
        })
        .map(|(card, letter, attr, modern)| {
            let how = if modern.eq_ignore_ascii_case(name) {
                format!("a modern addition to the Golden Dawn's {attr} trump")
            } else {
                format!("the Golden Dawn's {attr} trump, Hebrew letter {letter}")
            };
            factoid(name, card, format!("{card}: {how}."))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decan_cards_follow_the_golden_dawn() {
        assert_eq!(decan_card(0, 0), ("Two of Wands".to_string(), "Dominion", "Mars"));
        assert_eq!(decan_card(5, 2), ("Ten of Pentacles".to_string(), "Wealth", "Mercury"));
        assert_eq!(decan_card(11, 2), ("Ten of Cups".to_string(), "Perfected Success", "Mars"));
        assert_eq!(decan_card(10, 1), ("Six of Swords".to_string(), "Earned Success", "Mercury"));
        assert_eq!(decan_card(4, 0), ("Five of Wands".to_string(), "Strife", "Saturn"));
        // Every numbered card appears exactly once.
        let mut all: Vec<String> = (0..12).flat_map(|s| (0..3).map(move |d| decan_card(s, d).0)).collect();
        all.sort();
        all.dedup();
        assert_eq!(all.len(), 36);
    }

    #[test]
    fn face_lords_match_the_dignity_table() {
        use parabola_astro::tropical::dignity::face_lord;
        for i in 0..36 {
            let (_, _, lord) = decan_card(i / 3, i % 3);
            let got = format!("{:?}", face_lord(i as f64 * 10.0 + 5.0));
            assert_eq!(got, lord, "decan {i}");
        }
    }

    #[test]
    fn factoids_attach_to_decans_signs_and_planets() {
        assert_eq!(factoids_for("kb://decans/aquarius-2")[0].term, "Six of Swords");
        assert_eq!(factoids_for("kb://signs/leo")[0].term, "VIII Strength (XI in the Golden Dawn and Thoth order)");
        assert_eq!(factoids_for("kb://bodies/mars")[0].term, "XVI The Tower");
        assert_eq!(factoids_for("kb://bodies/neptune")[0].term, "XII The Hanged Man");
        assert_eq!(factoids_for("kb://bodies/saturn")[0].term, "XXI The World");
        assert!(factoids_for("kb://bodies/chiron").is_empty());
        assert!(courts_text().contains("Knight of Wands (Golden Dawn King) · Fire of Fire · 20° Scorpio – 20° Sagittarius"));
        assert!(courts_text().contains("King of Pentacles (Golden Dawn Prince) · Air of Earth · 20° Aries – 20° Taurus"));
    }

    #[test]
    fn lens_is_off_until_switched_on() {
        use crate::knowledge::{get_knowledge_article_in_root, list_knowledge_articles_filtered_in_root, list_tradition_lenses_in_root};
        let tmp = std::env::temp_dir().join(format!("tarot_lens_{}", std::process::id()));
        std::fs::create_dir_all(&tmp).unwrap();
        let tarot_factoid = |root: &std::path::Path| {
            get_knowledge_article_in_root(root, "kb://decans/aries-1")
                .map(|a| a.factoids.iter().any(|f| f.tradition == "tarot" && f.term == "Two of Wands"))
                .unwrap_or(false)
        };
        assert!(get_knowledge_article_in_root(&tmp, ENTRANCE_SLUG).is_some());
        assert!(get_knowledge_article_in_root(&tmp, "kb://tarot/major-arcana").is_none());
        assert!(!list_tradition_lenses_in_root(&tmp).iter().any(|l| l.id == "tarot"));
        assert!(!tarot_factoid(&tmp));

        crate::ui_theme::set_experiment_unlocked_in_root(&tmp, "tarot", true).unwrap();
        assert!(get_knowledge_article_in_root(&tmp, "kb://tarot/major-arcana").is_some());
        let lens = list_tradition_lenses_in_root(&tmp).into_iter().find(|l| l.id == "tarot").unwrap();
        assert_eq!(lens.kind, "adjacent");
        // 3 tables + 36 decans + 12 signs + 10 planets that gained a card.
        assert_eq!(lens.article_count, 61);
        assert!(tarot_factoid(&tmp));
        let in_lens = list_knowledge_articles_filtered_in_root(&tmp, None, None, Some(&["tarot".to_string()]), None, true);
        // The three tables plus every decan, sign and planet article that gained a card.
        assert!(in_lens.len() > 36, "{}", in_lens.len());
        let others = list_tradition_lenses_in_root(&tmp);
        assert!(others.iter().filter(|l| l.id != "tarot" && l.id != "human_design").all(|l| l.kind == "astrological"));

        crate::ui_theme::set_experiment_unlocked_in_root(&tmp, "tarot", false).unwrap();
        assert!(get_knowledge_article_in_root(&tmp, "kb://tarot/major-arcana").is_none());
        assert!(!tarot_factoid(&tmp));
        let _ = std::fs::remove_dir_all(&tmp);
    }
}
