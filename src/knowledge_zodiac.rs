//! Compiled Sign (12), Decan / Face (36), Nakshatra (27), and House / Bhāva (12)
//! Knowledgebase entries and canonical slug resolvers (`kb://signs/...`,
//! `kb://decans/...`, `kb://nakshatras/...`, `kb://houses/...`).

use std::sync::OnceLock;

use crate::knowledge::{
    ScienceFact, bf, make_knowledge_deep_link,
};
use crate::sabian::SIGN_PLATES;

#[derive(Clone, Copy)]
pub struct ZodiacSignMeta {
    pub index: usize,
    pub name: &'static str,
    pub slug: &'static str,
    pub glyph: &'static str,
    pub sanskrit_name: &'static str,
    pub element: &'static str,
    pub modality: &'static str,
    pub polarity: &'static str,
    pub traditional_ruler: &'static str,
    pub modern_ruler: Option<&'static str>,
    pub exaltation: &'static str,
    pub detriment: &'static str,
    pub fall: &'static str,
    pub day_triplicity: &'static str,
    pub night_triplicity: &'static str,
    pub part_triplicity: &'static str,
    pub overview: &'static str,
    pub astronomy_note: &'static str,
}

pub const SIGN_METAS: [ZodiacSignMeta; 12] = [
    ZodiacSignMeta {
        index: 0,
        name: "Aries",
        slug: "aries",
        glyph: "♈",
        sanskrit_name: "Mesha",
        element: "Fire",
        modality: "Cardinal (Chara)",
        polarity: "Masculine / Diurnal",
        traditional_ruler: "Mars",
        modern_ruler: None,
        exaltation: "Sun (19° Aries / 10° Vedic)",
        detriment: "Venus",
        fall: "Saturn (21° Aries / 20° Vedic)",
        day_triplicity: "Sun",
        night_triplicity: "Jupiter",
        part_triplicity: "Saturn",
        overview: "Initiatory equinoctial fire sign governed by Mars: direct action, pioneering separation from inertia, courage under uncertainty, and Decans ordered by Mars, Sun, and Venus.",
        astronomy_note: "Occupies 0°–30° ecliptic longitude starting at the March vernal equinoctial point in tropical coordinates (Sidereal Mesha aligns near ζ Piscium / Revati-Ashwini junction).",
    },
    ZodiacSignMeta {
        index: 1,
        name: "Taurus",
        slug: "taurus",
        glyph: "♉",
        sanskrit_name: "Vrishabha",
        element: "Earth",
        modality: "Fixed (Sthira)",
        polarity: "Feminine / Nocturnal",
        traditional_ruler: "Venus",
        modern_ruler: None,
        exaltation: "Moon (3° Taurus)",
        detriment: "Mars",
        fall: "None (Trad.) / Uranus (Mod.)",
        day_triplicity: "Venus",
        night_triplicity: "Moon",
        part_triplicity: "Mars",
        overview: "Fixed vernal earth sign governed by Venus and exalting the Moon: sensual stewardship, durable construction, rhythmic endurance, and fertile embodiment.",
        astronomy_note: "Occupies 30°–60° ecliptic longitude. Its stellar backdrop features the Hyades cluster, Aldebaran (α Tauri), and the Pleiades open cluster (η Tauri / Krittika).",
    },
    ZodiacSignMeta {
        index: 2,
        name: "Gemini",
        slug: "gemini",
        glyph: "♊",
        sanskrit_name: "Mithuna",
        element: "Air",
        modality: "Mutable (Dvisvabhava)",
        polarity: "Masculine / Diurnal",
        traditional_ruler: "Mercury",
        modern_ruler: None,
        exaltation: "North Node / Rahu (Trad. Vedic 20°)",
        detriment: "Jupiter",
        fall: "South Node / Ketu (Trad. Vedic)",
        day_triplicity: "Saturn",
        night_triplicity: "Mercury",
        part_triplicity: "Jupiter",
        overview: "Double-bodied spring air sign governed by Mercury: articulation, comparative symmetry, translation between viewpoints, and nimble pattern synthesis.",
        astronomy_note: "Occupies 60°–90° ecliptic longitude terminating at the northern summer solstice (90° = 0° Cancer). Hosts the galactic anticenter region.",
    },
    ZodiacSignMeta {
        index: 3,
        name: "Cancer",
        slug: "cancer",
        glyph: "♋",
        sanskrit_name: "Karka",
        element: "Water",
        modality: "Cardinal (Chara)",
        polarity: "Feminine / Nocturnal",
        traditional_ruler: "Moon",
        modern_ruler: None,
        exaltation: "Jupiter (15° Cancer / 5° Vedic)",
        detriment: "Saturn",
        fall: "Mars (28° Cancer)",
        day_triplicity: "Venus",
        night_triplicity: "Mars",
        part_triplicity: "Moon",
        overview: "Solstitial cardinal water sign ruled by the Moon and exalting Jupiter: protective containment, ancestral continuity, tidal attunement, and nurturing shelter.",
        astronomy_note: "Begins at 90° ecliptic longitude (summer solstice in the Northern Hemisphere) and spans 90°–120°. Contains the Beehive Cluster (M44 / Pushya).",
    },
    ZodiacSignMeta {
        index: 4,
        name: "Leo",
        slug: "leo",
        glyph: "♌",
        sanskrit_name: "Simha",
        element: "Fire",
        modality: "Fixed (Sthira)",
        polarity: "Masculine / Diurnal",
        traditional_ruler: "Sun",
        modern_ruler: None,
        exaltation: "None (Trad.)",
        detriment: "Saturn (Trad.), Uranus (Mod.)",
        fall: "None (Trad.)",
        day_triplicity: "Sun",
        night_triplicity: "Jupiter",
        part_triplicity: "Saturn",
        overview: "Fixed high-summer fire sign ruled by the Sun: central radiance, creative sovereignty, magnanimous leadership, and warm self-authenticity.",
        astronomy_note: "Spans 120°–150° ecliptic longitude, anchored visually in sidereal sky by the royal star Regulus (α Leonis / Magha).",
    },
    ZodiacSignMeta {
        index: 5,
        name: "Virgo",
        slug: "virgo",
        glyph: "♍",
        sanskrit_name: "Kanya",
        element: "Earth",
        modality: "Mutable (Dvisvabhava)",
        polarity: "Feminine / Nocturnal",
        traditional_ruler: "Mercury",
        modern_ruler: None,
        exaltation: "Mercury (15° Virgo)",
        detriment: "Jupiter, Neptune (Mod.)",
        fall: "Venus (27° Virgo)",
        day_triplicity: "Venus",
        night_triplicity: "Moon",
        part_triplicity: "Mars",
        overview: "Double-bodied late-summer earth sign where Mercury rules both domicile and exaltation: discernment, diagnostic craft, refinement, and orderly service.",
        astronomy_note: "Spans 150°–180° ecliptic longitude leading into the September equinox (180° = 0° Libra). Home to bright star Spica (α Virginis / Chitra).",
    },
    ZodiacSignMeta {
        index: 6,
        name: "Libra",
        slug: "libra",
        glyph: "♎",
        sanskrit_name: "Tula",
        element: "Air",
        modality: "Cardinal (Chara)",
        polarity: "Masculine / Diurnal",
        traditional_ruler: "Venus",
        modern_ruler: None,
        exaltation: "Saturn (21° Libra / 20° Vedic)",
        detriment: "Mars",
        fall: "Sun (19° Libra / 10° Vedic)",
        day_triplicity: "Saturn",
        night_triplicity: "Mercury",
        part_triplicity: "Jupiter",
        overview: "Equinoctial cardinal air sign governed by Venus and exalting Saturn: contractual equilibrium, aesthetic proportion, diplomacy, and structured reciprocity.",
        astronomy_note: "Begins at 180° ecliptic longitude (September equinox in tropical coordinates) and spans 180°–210°.",
    },
    ZodiacSignMeta {
        index: 7,
        name: "Scorpio",
        slug: "scorpio",
        glyph: "♏",
        sanskrit_name: "Vrishchika",
        element: "Water",
        modality: "Fixed (Sthira)",
        polarity: "Feminine / Nocturnal",
        traditional_ruler: "Mars",
        modern_ruler: Some("Pluto"),
        exaltation: "None (Trad.) / Ketu (Vedic var.)",
        detriment: "Venus",
        fall: "Moon (3° Scorpio)",
        day_triplicity: "Venus",
        night_triplicity: "Mars",
        part_triplicity: "Moon",
        overview: "Fixed autumn water sign governed traditionally by Mars (with Pluto as modern co-ruler): depth investigation, alchemical intensity, strategic focus, and resilient bond-forming.",
        astronomy_note: "Spans 210°–240° ecliptic longitude. Passes through the southern Milky Way near red supergiant Antares (α Scorpii / Jyeshtha).",
    },
    ZodiacSignMeta {
        index: 8,
        name: "Sagittarius",
        slug: "sagittarius",
        glyph: "♐",
        sanskrit_name: "Dhanu",
        element: "Fire",
        modality: "Mutable (Dvisvabhava)",
        polarity: "Masculine / Diurnal",
        traditional_ruler: "Jupiter",
        modern_ruler: None,
        exaltation: "South Node / Ketu (Vedic)",
        detriment: "Mercury",
        fall: "North Node / Rahu (Vedic)",
        day_triplicity: "Sun",
        night_triplicity: "Jupiter",
        part_triplicity: "Saturn",
        overview: "Double-bodied fire sign ruled by Jupiter: cosmological horizon-seeking, synthesis of law and philosophy, long-range navigation, and optimistic teaching.",
        astronomy_note: "Spans 240°–270° ecliptic longitude leading to the December winter solstice and sweeping across Sagittarius A* (Galactic Center at ~27° tropical Sagittarius).",
    },
    ZodiacSignMeta {
        index: 9,
        name: "Capricorn",
        slug: "capricorn",
        glyph: "♑",
        sanskrit_name: "Makara",
        element: "Earth",
        modality: "Cardinal (Chara)",
        polarity: "Feminine / Nocturnal",
        traditional_ruler: "Saturn",
        modern_ruler: None,
        exaltation: "Mars (28° Capricorn)",
        detriment: "Moon",
        fall: "Jupiter (15° Capricorn / 5° Vedic)",
        day_triplicity: "Venus",
        night_triplicity: "Moon",
        part_triplicity: "Mars",
        overview: "Solstitial cardinal earth sign governed by Saturn and exalting Mars: institutional architecture, disciplined climbing, strategic austerity, and long-horizon mastery.",
        astronomy_note: "Begins at 270° ecliptic longitude (Tropic of Capricorn / December solstice in tropical coordinates) and spans 270°–300°.",
    },
    ZodiacSignMeta {
        index: 10,
        name: "Aquarius",
        slug: "aquarius",
        glyph: "♒",
        sanskrit_name: "Kumbha",
        element: "Air",
        modality: "Fixed (Sthira)",
        polarity: "Masculine / Diurnal",
        traditional_ruler: "Saturn",
        modern_ruler: Some("Uranus"),
        exaltation: "None (Trad.)",
        detriment: "Sun",
        fall: "None (Trad.)",
        day_triplicity: "Saturn",
        night_triplicity: "Mercury",
        part_triplicity: "Jupiter",
        overview: "Fixed winter air sign governed traditionally by Saturn (with Uranus as modern co-ruler): systemic distributive vision, civic networks, objective reform, and shared commons.",
        astronomy_note: "Spans 300°–330° ecliptic longitude across a region rich in ancient water constellations (Aquarius / Shatabhisha / Dhanishtha).",
    },
    ZodiacSignMeta {
        index: 11,
        name: "Pisces",
        slug: "pisces",
        glyph: "♓",
        sanskrit_name: "Meena",
        element: "Water",
        modality: "Mutable (Dvisvabhava)",
        polarity: "Feminine / Nocturnal",
        traditional_ruler: "Jupiter",
        modern_ruler: Some("Neptune"),
        exaltation: "Venus (27° Pisces)",
        detriment: "Mercury",
        fall: "Mercury (15° Pisces)",
        day_triplicity: "Venus",
        night_triplicity: "Mars",
        part_triplicity: "Moon",
        overview: "Double-bodied water sign governed traditionally by Jupiter (modern Neptune) and exalting Venus: oceanic boundary dissolution, poetic compassion, synthesis, and release before Aries renewal.",
        astronomy_note: "Spans the final 30° of the ecliptic (330°–360°), returning full circle to the vernal equinoctial point at 0° Aries.",
    },
];

#[derive(Clone, Copy)]
pub struct NakshatraMeta {
    pub index: usize,
    pub name: &'static str,
    pub slug: &'static str,
    pub short_code: &'static str,
    pub lord: &'static str,
    pub vimshottari_years: u8,
    pub symbol_name: &'static str,
    pub deity: &'static str,
    pub gana: &'static str,
    pub yogatra: &'static str,
    pub shakti: &'static str,
    pub interpretation: &'static str,
}

pub const NAKSHATRA_METAS: [NakshatraMeta; 27] = [
    NakshatraMeta {
        index: 0, name: "Ashwini", slug: "ashwini", short_code: "Asw", lord: "Ketu", vimshottari_years: 7,
        symbol_name: "Horse Head", deity: "Ashwini Kumaras (Divine Physicians)", gana: "Deva",
        yogatra: "β / γ Arietis (Sheratan / Mesarthim)", shakti: "Śīghravyāpanī (Shighravyapani — Swift healing & initiation)",
        interpretation: "First lunar mansion at the sidereal zero point (0°00′–13°20′ Mesha): rapid remedies, spontaneous departures, vital renewal, and swift emergency action.",
    },
    NakshatraMeta {
        index: 1, name: "Bharani", slug: "bharani", short_code: "Bha", lord: "Venus", vimshottari_years: 20,
        symbol_name: "Vessel / Yoni", deity: "Yama (Lord of Restraint & Dharma)", gana: "Manushya",
        yogatra: "35 / 39 / 41 Arietis (Musca Borealis)", shakti: "Apabharani (Bearing & cleansing thresholds)",
        interpretation: "Second mansion (13°20′–26°40′ Mesha): gestation under pressure, moral responsibility, carrying life through creative and finite limits.",
    },
    NakshatraMeta {
        index: 2, name: "Krittika", slug: "krittika", short_code: "Kri", lord: "Sun", vimshottari_years: 6,
        symbol_name: "Flame / Razor", deity: "Agni (Sacred Fire)", gana: "Rakshasa",
        yogatra: "η Tauri (Alcyone — Pleiades)", shakti: "Dahana (Power to burn impurities)",
        interpretation: "Solar asterism spanning the Aries–Taurus cusp (26°40′ Mesha–10°00′ Vrishabha): razor clarity, catalytic critique, protective austerity, and purifying heat.",
    },
    NakshatraMeta {
        index: 3, name: "Rohini", slug: "rohini", short_code: "Roh", lord: "Moon", vimshottari_years: 10,
        symbol_name: "Chariot Wheel", deity: "Brahma / Prajapati (Creator)", gana: "Manushya",
        yogatra: "α Tauri (Aldebaran)", shakti: "Rohana (Growth & fertile abundance)",
        interpretation: "Moon's beloved fixed mansion in mid-Taurus (10°00′–23°20′ Vrishabha): artistic magnetism, agricultural fertility, cultivation, and sensual charm.",
    },
    NakshatraMeta {
        index: 4, name: "Mrigashira", slug: "mrigashira", short_code: "Mri", lord: "Mars", vimshottari_years: 7,
        symbol_name: "Antlered Deer", deity: "Soma (Nectar of the Moon)", gana: "Deva",
        yogatra: "λ Orionis (Meissa)", shakti: "Prinana (Searching & fulfilling quest)",
        interpretation: "Bridge mansion from Taurus to Gemini (23°20′ Vrishabha–6°40′ Mithuna): tireless curiosity, subtle scenting of truth, wandering research, and gentle vigilance.",
    },
    NakshatraMeta {
        index: 5, name: "Ardra", slug: "ardra", short_code: "Ard", lord: "Rahu", vimshottari_years: 18,
        symbol_name: "Teardrop", deity: "Rudra (Storm & Dissolution)", gana: "Manushya",
        yogatra: "α Orionis (Betelgeuse)", shakti: "Yatna (Clearing effort through storm)",
        interpretation: "Storm-lit Gemini mansion (6°40′–20°00′ Mithuna): emotional catharsis, scientific rupture, cleansing rain after arid tension, and piercing intellect.",
    },
    NakshatraMeta {
        index: 6, name: "Punarvasu", slug: "punarvasu", short_code: "Pun", lord: "Jupiter", vimshottari_years: 16,
        symbol_name: "Bow & Arrow", deity: "Aditi (Mother of Bounds Unlimited)", gana: "Deva",
        yogatra: "β / α Geminorum (Pollux & Castor)", shakti: "Vasutva Prapana (Restoration & safe return)",
        interpretation: "Air-to-water cusp mansion (20°00′ Mithuna–3°20′ Karka): resilient bounce-back after storms, cyclical replenishment, homecoming, and generous shelter.",
    },
    NakshatraMeta {
        index: 7, name: "Pushya", slug: "pushya", short_code: "Pus", lord: "Saturn", vimshottari_years: 19,
        symbol_name: "Lotus Bud", deity: "Brihaspati (Priest of Sacred Counsel)", gana: "Deva",
        yogatra: "δ Cancri (Asellus Australis — Beehive Cluster)", shakti: "Brahmavarchasa (Spiritual & nutritive blossoming)",
        interpretation: "Center of sidereal Cancer (3°20′–16°40′ Karka): traditional pinnacle of auspicious nourishment, steady counsel, patient mentorship, and institutional care.",
    },
    NakshatraMeta {
        index: 8, name: "Ashlesha", slug: "ashlesha", short_code: "Ash", lord: "Mercury", vimshottari_years: 17,
        symbol_name: "Coiled Serpent", deity: "Nagas (Serpent Guardians)", gana: "Rakshasa",
        yogatra: "ε / δ / ζ Hydrae", shakti: "Visashleshana (Potency to discern & disarm)",
        interpretation: "Final Cancer mansion (16°40′–30°00′ Karka): coiled kundalini insight, psychological strategy, hypnotic focus, and medicinal transmutation.",
    },
    NakshatraMeta {
        index: 9, name: "Magha", slug: "magha", short_code: "Mag", lord: "Ketu", vimshottari_years: 7,
        symbol_name: "Royal Crown", deity: "Pitris (Ancestral Forebears)", gana: "Rakshasa",
        yogatra: "α Leonis (Regulus)", shakti: "Tyage Kshepani (Ancestral dignity & stewardship)",
        interpretation: "Throne mansion at the threshold of Leo (0°00′–13°20′ Simha): lineage continuity, ceremonial reverence, royal bearing, and honoring heritage.",
    },
    NakshatraMeta {
        index: 10, name: "Purva Phalguni", slug: "purva-phalguni", short_code: "PPh", lord: "Venus", vimshottari_years: 20,
        symbol_name: "Hammock", deity: "Bhaga (Lord of Delight & Alliance)", gana: "Manushya",
        yogatra: "δ Leonis (Zosma)", shakti: "Prajanana (Creative procreation & celebration)",
        interpretation: "Mid-Leo Venusian mansion (13°20′–26°40′ Simha): restorative rest, artistic play, affectionate union, and joyous creative fruition.",
    },
    NakshatraMeta {
        index: 11, name: "Uttara Phalguni", slug: "uttara-phalguni", short_code: "UPh", lord: "Sun", vimshottari_years: 6,
        symbol_name: "Bedframe", deity: "Aryaman (Patron of Contracts & Honor)", gana: "Manushya",
        yogatra: "β Leonis (Denebola)", shakti: "Chayani (Prosperity via trusted oaths)",
        interpretation: "Leo–Virgo bridge mansion (26°40′ Simha–10°00′ Kanya): structured friendship, durable marriage vows, civic philanthropy, and dependable organization.",
    },
    NakshatraMeta {
        index: 12, name: "Hasta", slug: "hasta", short_code: "Has", lord: "Moon", vimshottari_years: 10,
        symbol_name: "Open Palm", deity: "Savitar (Stimulating Solar Artisan)", gana: "Deva",
        yogatra: "δ Corvi (Algorab)", shakti: "Hasta Sthapaniya Agama (Placing skill directly in hand)",
        interpretation: "Manual dexterity mansion in Virgo (10°00′–23°20′ Kanya): craftsmanship, sleight-of-hand agility, applied healing, and turning abstract ideas tactile.",
    },
    NakshatraMeta {
        index: 13, name: "Chitra", slug: "chitra", short_code: "Chi", lord: "Mars", vimshottari_years: 7,
        symbol_name: "Bright Jewel", deity: "Tvaṣṭṛ (Tvashtar) / Vishvakarma (Celestial Architect)", gana: "Rakshasa",
        yogatra: "α Virginis (Spica — Zero Sidereal Reference)", shakti: "Punya Chayani (Accumulating merit through form)",
        interpretation: "Brilliantly poised across Virgo–Libra (23°20′ Kanya–6°40′ Tula, opposite 0° Mesha in Chitrapaksha Lahiri): sculptural design, luminous symmetry, and multifaceted beauty.",
    },
    NakshatraMeta {
        index: 14, name: "Swati", slug: "swati", short_code: "Swa", lord: "Rahu", vimshottari_years: 18,
        symbol_name: "Swaying Shoot", deity: "Vayu (Lord of Winds & Breath)", gana: "Deva",
        yogatra: "α Boötis (Arcturus)", shakti: "Pradhvamsa (Wind-borne flexibility & trade)",
        interpretation: "Autonomous Libra mansion (6°40′–20°00′ Tula): bending without breaking in shifting winds, independent diplomacy, commerce, and self-rooted poise.",
    },
    NakshatraMeta {
        index: 15, name: "Vishakha", slug: "vishakha", short_code: "Vis", lord: "Jupiter", vimshottari_years: 16,
        symbol_name: "Triumphal Arch", deity: "Indragni (Dual Storm-Fire Sovereignty)", gana: "Rakshasa",
        yogatra: "α / β Librae (Zubenelgenubi / Zubeneschamali)", shakti: "Vyapani (One-pointed achievement & harvest)",
        interpretation: "Libra–Scorpio threshold mansion (20°00′ Tula–3°20′ Vrishchika): forked determination coalescing into triumphant focus, tireless ambition, and ripened fruit.",
    },
    NakshatraMeta {
        index: 16, name: "Anuradha", slug: "anuradha", short_code: "Anu", lord: "Saturn", vimshottari_years: 19,
        symbol_name: "Stemmed Lotus", deity: "Mitra (Lord of Alliances & Friendship)", gana: "Deva",
        yogatra: "δ Scorpii (Dschubba)", shakti: "Radhana (Devotional solidarity under strain)",
        interpretation: "Devotional mid-Scorpio mansion (3°20′–16°40′ Vrishchika): enduring loyalty in adverse seasons, hidden organizational grit, and blooming above deep water.",
    },
    NakshatraMeta {
        index: 17, name: "Jyeshtha", slug: "jyeshtha", short_code: "Jye", lord: "Mercury", vimshottari_years: 17,
        symbol_name: "Royal Umbrella", deity: "Indra (Ruler of Cosmic Order)", gana: "Rakshasa",
        yogatra: "α Scorpii (Antares)", shakti: "Arohana (Ascent to seniority & protection)",
        interpretation: "Senior-most Scorpio mansion (16°40′–30°00′ Vrishchika): protective authority forged through trials, sharp occult acuity, and strategic guardianship.",
    },
    NakshatraMeta {
        index: 18, name: "Mula", slug: "mula", short_code: "Mul", lord: "Ketu", vimshottari_years: 7,
        symbol_name: "Tied Roots", deity: "Nirriti (Goddess of Uprooting & Truth)", gana: "Rakshasa",
        yogatra: "λ Scorpii (Shaula)", shakti: "Barhana (Breaking down to root essence)",
        interpretation: "Galactic-core Sagittarius mansion (0°00′–13°20′ Dhanu): investigating first causes, stripping away ornament to expose bedrock reality, and radical philosophy.",
    },
    NakshatraMeta {
        index: 19, name: "Purva Ashadha", slug: "purva-ashadha", short_code: "PAs", lord: "Venus", vimshottari_years: 20,
        symbol_name: "Winnowing Fan", deity: "Apah (Cosmic Waters)", gana: "Manushya",
        yogatra: "δ Sagittarii (Kaus Media)", shakti: "Varchograhana (Invincible energizing conviction)",
        interpretation: "Unconquered mid-Sagittarius mansion (13°20′–26°40′ Dhanu): buoyant morale, winnowing chaff from essence, fluid persuasion, and rejuvenating zeal.",
    },
    NakshatraMeta {
        index: 20, name: "Uttara Ashadha", slug: "uttara-ashadha", short_code: "UAs", lord: "Sun", vimshottari_years: 6,
        symbol_name: "Elephant Tusk", deity: "Vishvedevas (Universal Principles)", gana: "Manushya",
        yogatra: "σ Sagittarii (Nunki)", shakti: "Apradhrishya (Unassailable final victory)",
        interpretation: "Sagittarius–Capricorn cusp mansion (26°40′ Dhanu–10°00′ Makara): patient, ethical endurance across collective consensus leading to irreversible attainment.",
    },
    NakshatraMeta {
        index: 21, name: "Shravana", slug: "shravana", short_code: "Shr", lord: "Moon", vimshottari_years: 10,
        symbol_name: "Three Footprints", deity: "Vishnu (Preserver Stepping Three Realms)", gana: "Deva",
        yogatra: "α Aquilae (Altair)", shakti: "Samhanana (Deep listening & connecting lore)",
        interpretation: "Heart of Capricorn (10°00′–23°20′ Makara): attentive ear, oral transmission of wisdom, organizational poise, and quiet strategic observance.",
    },
    NakshatraMeta {
        index: 22, name: "Dhanishtha", slug: "dhanishta", short_code: "Dha", lord: "Mars", vimshottari_years: 7,
        symbol_name: "Damru Drum", deity: "Ashta Vasus (Eight Elemental Treasures)", gana: "Rakshasa",
        yogatra: "β Delphini (Rotanev)", shakti: "Khyapayitri (Resonant wealth & rhythmic fame)",
        interpretation: "Capricorn–Aquarius cusp mansion (23°20′ Makara–6°40′ Kumbha): martial percussion, disciplined synchronization in ensemble teams, and tangible prosperity.",
    },
    NakshatraMeta {
        index: 23, name: "Shatabhisha", slug: "shatabhisha", short_code: "Sha", lord: "Rahu", vimshottari_years: 18,
        symbol_name: "Healing Circle", deity: "Varuna (Keeper of Cosmic Laws & Remedies)", gana: "Rakshasa",
        yogatra: "λ Aquarii (Hydor)", shakti: "Bheshaja (A hundred medicines & containment)",
        interpretation: "Mid-Aquarius mansion (6°40′–20°00′ Kumbha): austere privacy, technical systems diagnostics, pharmacological healing, and confronting hidden complexity.",
    },
    NakshatraMeta {
        index: 24, name: "Purva Bhadrapada", slug: "purva-bhadrapada", short_code: "PBh", lord: "Jupiter", vimshottari_years: 16,
        symbol_name: "Sword Blade", deity: "Aja Ekapada (One-Footed Lightning Being)", gana: "Manushya",
        yogatra: "α Pegasi (Markab)", shakti: "Yajamana Udyamana (Elevating inner fire)",
        interpretation: "Aquarius–Pisces boundary mansion (20°00′ Kumbha–3°20′ Meena): scorching idealism, austere penance, fierce honesty, and Janus-faced vision.",
    },
    NakshatraMeta {
        index: 25, name: "Uttara Bhadrapada", slug: "uttara-bhadrapada", short_code: "UBh", lord: "Saturn", vimshottari_years: 19,
        symbol_name: "Twin Serpents", deity: "Ahir Budhnya (Serpent of Ocean Depths)", gana: "Manushya",
        yogatra: "γ Pegasi / α Andromedae (Algenib / Alpheratz)", shakti: "Varshodyamana (Monsoon rain stabilizing soil)",
        interpretation: "Deep-water Pisces mansion (3°20′–16°40′ Meena): contemplative composure, timeless patience, grounded compassion, and quiet oceanic depth.",
    },
    NakshatraMeta {
        index: 26, name: "Revati", slug: "revati", short_code: "Rev", lord: "Mercury", vimshottari_years: 17,
        symbol_name: "Swimming Fish", deity: "Pushan (Shepherd of Safe Journeys)", gana: "Deva",
        yogatra: "ζ Piscium (Revati Epoch Fiducial Star)", shakti: "Kshiradyapani (Nourishing safe passage home)",
        interpretation: "Final lunar mansion closing the 360° circle (16°40′–30°00′ Meena): gentle guidance across boundaries, empathetic imagination, hospitality, and safe completion.",
    },
];

pub(crate) const CHALDEAN_FACE_RULERS: [&str; 7] = [
    "Mars", "Sun", "Venus", "Mercury", "Moon", "Saturn", "Jupiter",
];

fn body_slug_for_name(name: &str) -> &'static str {
    match name {
        "Sun" => "kb://bodies/sun",
        "Moon" => "kb://bodies/moon",
        "Mercury" => "kb://bodies/mercury",
        "Venus" => "kb://bodies/venus",
        "Mars" => "kb://bodies/mars",
        "Jupiter" => "kb://bodies/jupiter",
        "Saturn" => "kb://bodies/saturn",
        "Uranus" => "kb://bodies/uranus",
        "Neptune" => "kb://bodies/neptune",
        "Pluto" => "kb://bodies/pluto",
        _ => "kb://bodies/lunar-nodes",
    }
}

pub fn nakshatra_indices_for_sign(sign0to11: usize) -> Vec<usize> {
    let s = sign0to11 % 12;
    let mut out = Vec::new();
    for t in 0..9 {
        let nak = ((s * 9 + t) / 4).min(26);
        if !out.contains(&nak) {
            out.push(nak);
        }
    }
    out
}

fn format_nak_degree(total_arcmin: usize) -> String {
    let sign_idx = (total_arcmin / 1800) % 12;
    let in_sign = total_arcmin % 1800;
    let deg = in_sign / 60;
    let min = in_sign % 60;
    format!(
        "{deg}°{min:02}′ {} ({})",
        SIGN_METAS[sign_idx].sanskrit_name, SIGN_METAS[sign_idx].name
    )
}

fn strip_kb_prefix<'a>(raw: &str, prefixes: &[&str], owned_buf: &'a mut String) -> Option<&'a str> {
    let lower = raw
        .trim()
        .split('?')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    let stripped = lower
        .strip_prefix("parabola://v1/knowledge/")
        .or_else(|| lower.strip_prefix("parabola://knowledge/"))
        .or_else(|| lower.strip_prefix("kb://"))
        .unwrap_or(&lower)
        .trim_matches('/');
    for p in prefixes {
        if let Some(rest) = stripped.strip_prefix(p) {
            *owned_buf = rest.trim().to_string();
            return Some(owned_buf.as_str());
        }
    }
    None
}

pub fn parse_sign_slug_index(raw: &str) -> Option<usize> {
    let mut buf = String::new();
    let clean = strip_kb_prefix(raw, &["signs/", "sign/", "rashi/"], &mut buf)?.replace('_', "-");
    if let Ok(num) = clean.parse::<usize>()
        && (1..=12).contains(&num)
    {
        return Some(num - 1);
    }
    SIGN_METAS
        .iter()
        .position(|s| s.slug == clean || s.sanskrit_name.to_ascii_lowercase() == clean)
}

pub fn parse_decan_slug_index(raw: &str) -> Option<usize> {
    let mut buf = String::new();
    let clean = strip_kb_prefix(raw, &["decans/", "decan/"], &mut buf)?.replace('_', "-");
    if let Ok(num) = clean.parse::<usize>()
        && (1..=36).contains(&num)
    {
        return Some(num - 1);
    }
    let (sign_part, dec_part) = clean.rsplit_once('-')?;
    let sign_idx = SIGN_METAS.iter().position(|s| s.slug == sign_part)?;
    let dec_num = dec_part.parse::<usize>().ok()?;
    if (1..=3).contains(&dec_num) {
        Some(sign_idx * 3 + (dec_num - 1))
    } else {
        None
    }
}

pub fn parse_nakshatra_slug_index(raw: &str) -> Option<usize> {
    let mut buf = String::new();
    let clean =
        strip_kb_prefix(raw, &["nakshatras/", "nakshatra/", "naks/"], &mut buf)?.replace(['_', ' '], "-");
    if let Ok(num) = clean.parse::<usize>()
        && (1..=27).contains(&num)
    {
        return Some(num - 1);
    }
    if clean == "dhanishtha" || clean == "shravishtha" {
        return Some(22);
    }
    NAKSHATRA_METAS
        .iter()
        .position(|n| n.slug == clean || n.short_code.to_ascii_lowercase() == clean)
}

pub fn is_builtin_zodiac_kb_slug(raw: &str) -> bool {
    parse_sign_slug_index(raw).is_some()
        || parse_decan_slug_index(raw).is_some()
        || parse_nakshatra_slug_index(raw).is_some()
        || parse_house_slug_index(raw).is_some()
}

fn build_sign_article(idx: usize) -> crate::knowledge::KnowledgeArticle {
    let m = SIGN_METAS[idx];
    let plate = SIGN_PLATES[idx];
    let slug = format!("kb://signs/{}", m.slug);
    let prev_slug = format!("kb://signs/{}", SIGN_METAS[(idx + 11) % 12].slug);
    let next_slug = format!("kb://signs/{}", SIGN_METAS[(idx + 1) % 12].slug);
    let opp_slug = format!("kb://signs/{}", SIGN_METAS[(idx + 6) % 12].slug);
    let abs_start = idx * 30;
    let abs_end = abs_start + 30;
    let mod_note = m
        .modern_ruler
        .map(|mr| format!(" (Modern Co-Ruler: {mr})"))
        .unwrap_or_default();

    let mut related_slugs = vec![
        prev_slug,
        next_slug,
        opp_slug,
        body_slug_for_name(m.traditional_ruler).to_string(),
    ];
    for dec in 1..=3 {
        related_slugs.push(format!("kb://decans/{}-{dec}", m.slug));
    }
    for nak_idx in nakshatra_indices_for_sign(idx) {
        related_slugs.push(format!("kb://nakshatras/{}", NAKSHATRA_METAS[nak_idx].slug));
    }
    related_slugs.push("kb://traditions/essential-dignities-receptions".to_string());
    related_slugs.push("kb://traditions/decans-faces".to_string());

    let science_facts = vec![
        ScienceFact {
            label: "Ecliptic Longitude".to_string(),
            value: format!("{abs_start}°–{abs_end}° ({} / {})", m.name, m.sanskrit_name),
        },
        ScienceFact {
            label: "Element & Modality".to_string(),
            value: format!("{} • {}", m.element, m.modality),
        },
        ScienceFact {
            label: "Domicile Ruler".to_string(),
            value: format!("{}{}", m.traditional_ruler, mod_note),
        },
        ScienceFact {
            label: "Exaltation / Fall".to_string(),
            value: format!("Exalt: {} • Fall: {}", m.exaltation, m.fall),
        },
        ScienceFact {
            label: "Dorothean Triplicity".to_string(),
            value: format!(
                "Day: {} • Night: {} • Part: {}",
                m.day_triplicity, m.night_triplicity, m.part_triplicity
            ),
        },
    ];

    let dec1 = CHALDEAN_FACE_RULERS[(idx * 3) % 7];
    let dec2 = CHALDEAN_FACE_RULERS[(idx * 3 + 1) % 7];
    let dec3 = CHALDEAN_FACE_RULERS[(idx * 3 + 2) % 7];
    let naks_summary: Vec<&str> = nakshatra_indices_for_sign(idx)
        .into_iter()
        .map(|ni| NAKSHATRA_METAS[ni].name)
        .collect();

    let key = format!("sign_{}", m.slug);
    let factoids = vec![
        bf(
            "astronomy",
            &format!("{key}_astro"),
            &format!("30° Ecliptic Sector ({abs_start}°–{abs_end}°)"),
            m.astronomy_note,
        ),
        bf(
            "hellenistic",
            &format!("{key}_hellen"),
            &format!("Domicile of {} & Dorothean Triplicity", m.traditional_ruler),
            &format!(
                "Steered by {}; Exaltation: {}; Detriment: {}; Fall: {}. Triplicity lords: Day {}, Night {}, Participating {}.",
                m.traditional_ruler,
                m.exaltation,
                m.detriment,
                m.fall,
                m.day_triplicity,
                m.night_triplicity,
                m.part_triplicity
            ),
        ),
        bf(
            "medieval",
            &format!("{key}_med"),
            &format!("Three 10° Chaldean Faces ({dec1}, {dec2}, {dec3})"),
            &format!(
                "First Decan (0°–10°): {dec1}; Second Decan (10°–20°): {dec2}; Third Decan (20°–30°): {dec3}."
            ),
        ),
        bf(
            "vedic",
            &format!("{key}_vedic"),
            &format!("Sidereal {} Rashi & Overlapping Nakshatras", m.sanskrit_name),
            &format!(
                "Called {} in Jyotisha ({} Rashi). Houses the sidereal Nakshatra quarters of {}.",
                m.sanskrit_name,
                m.modality,
                naks_summary.join(", ")
            ),
        ),
    ];

    crate::knowledge::KnowledgeArticle {
        expansion: None,
        slug: slug.clone(),
        category: "signs".to_string(),
        title: format!("{} {} ({})", m.glyph, m.name, m.sanskrit_name),
        subtitle: format!(
            "{} • {} • Ruler: {}{}",
            m.element, m.modality, m.traditional_ruler, mod_note
        ),
        symbol: m.glyph.to_string(),
        astronomy: m.astronomy_note.to_string(),
        astrology: format!(
            "{}\n\nDomicile Ruler: {}{}. Exaltation: {}. Detriment: {}. Fall: {}. Polarity: {}.",
            m.overview, m.traditional_ruler, mod_note, m.exaltation, m.detriment, m.fall, m.polarity
        ),
        preparation_notes: format!(
            "Click any {} sector or degree badge on PARABOLA's Circular Wheel or Vedic Square to inspect its sign rulerships, overlapping Decans ({dec1}/{dec2}/{dec3}), and Nakshatras ({}).",
            m.name,
            naks_summary.join(", ")
        ),
        keywords: vec![
            m.name.to_string(),
            m.sanskrit_name.to_string(),
            m.element.to_string(),
            m.modality.to_string(),
            m.traditional_ruler.to_string(),
            "Zodiac Sign".to_string(),
        ],
        related_slugs,
        preset_query_key: None,
        image_asset: Some(plate.image_asset.to_string()),
        nasa_id: Some(format!("PD-1824 • Urania's Mirror ({})", plate.plate_title)),
        nasa_credit: Some(format!(
            "Sidney Hall — Urania's Mirror ({}, London, 1824) • Public Domain",
            plate.plate_title
        )),
        nasa_url: Some(plate.image_source_url.to_string()),
        science_facts,
        sources: vec![
            "Ptolemy — Tetrabiblos (Essential Dignities & Zodiac Sectors)".to_string(),
            "Dorotheus of Sidon — Carmen Astrologicum (Triplicities)".to_string(),
            "Brihat Parashara Hora Shastra (Rashi Characteristics)".to_string(),
        ],
        deep_link_uri: make_knowledge_deep_link(&slug),
        traditions: vec![
            "astronomy".to_string(),
            "hellenistic".to_string(),
            "medieval".to_string(),
            "vedic".to_string(),
        ],
        user_tags: Vec::new(),
        factoids,
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

fn build_decan_article(idx: usize) -> crate::knowledge::KnowledgeArticle {
    let sign_idx = idx / 3;
    let dec0 = idx % 3;
    let dec = dec0 + 1;
    let sign = SIGN_METAS[sign_idx];
    let plate = SIGN_PLATES[sign_idx];
    let chaldean_ruler = CHALDEAN_FACE_RULERS[idx % 7];
    let d3_sign_idx = (sign_idx + dec0 * 4) % 12;
    let d3_sign = SIGN_METAS[d3_sign_idx];
    let start_deg = dec0 * 10;
    let end_deg = start_deg + 10;
    let abs_start = idx * 10;
    let abs_end = abs_start + 10;
    let roman = ["I", "II", "III"][dec0];
    let slug = format!("kb://decans/{}-{dec}", sign.slug);
    let prev_idx = if idx == 0 { 35 } else { idx - 1 };
    let next_idx = if idx == 35 { 0 } else { idx + 1 };
    let prev_slug = format!(
        "kb://decans/{}-{}",
        SIGN_METAS[prev_idx / 3].slug,
        (prev_idx % 3) + 1
    );
    let next_slug = format!(
        "kb://decans/{}-{}",
        SIGN_METAS[next_idx / 3].slug,
        (next_idx % 3) + 1
    );

    let key = format!("dec_{}_{dec}", sign.slug);
    let science_facts = vec![
        ScienceFact {
            label: "Sign Span".to_string(),
            value: format!("{start_deg}°–{end_deg}° {} (Decan {roman} / 3)", sign.name),
        },
        ScienceFact {
            label: "Absolute Ecliptic".to_string(),
            value: format!("{abs_start}°–{abs_end}° (Face #{} of 36)", idx + 1),
        },
        ScienceFact {
            label: "Chaldean Face Ruler".to_string(),
            value: chaldean_ruler.to_string(),
        },
        ScienceFact {
            label: "Triplicity / Drekkana D-3".to_string(),
            value: format!(
                "{} {} (Lord: {})",
                d3_sign.glyph, d3_sign.name, d3_sign.traditional_ruler
            ),
        },
    ];

    let factoids = vec![
        bf(
            "hellenistic",
            &format!("{key}_face"),
            &format!("Chaldean Face Ruler: {chaldean_ruler} (Face #{}/36)", idx + 1),
            &format!(
                "{} Decan {dec} spans {start_deg}°–{end_deg}° {}. Under descending Chaldean planetary speed (♄ ♃ ♂ ☉ ♀ ☿ ☽ starting at 0° Aries with Mars), a planet positioned here receives minor essential dignity (+1 Face) when it is {chaldean_ruler}.",
                sign.name, sign.name
            ),
        ),
        bf(
            "vedic",
            &format!("{key}_d3"),
            &format!("Drekkana (D-3) Harmonic: {} ({})", d3_sign.name, d3_sign.sanskrit_name),
            &format!(
                "In Vedic Parashari Drekkana (D-3) and modern element-triplicity decanates, the {roman} decan of {} ({}) projects harmonically into {} ({}, governed by {}).",
                sign.name,
                sign.sanskrit_name,
                d3_sign.name,
                d3_sign.sanskrit_name,
                d3_sign.traditional_ruler
            ),
        ),
        bf(
            "astronomy",
            &format!("{key}_astro"),
            &format!("Ecliptic Partition {abs_start}°–{abs_end}°"),
            &format!(
                "Represents a uniform 10° ecliptic arc (1/36 of the celestial circle) aligned with ancient Egyptian 10-day heliacal decanal calendars."
            ),
        ),
    ];

    crate::knowledge::KnowledgeArticle {
        expansion: None,
        slug: slug.clone(),
        category: "decans".to_string(),
        title: format!(
            "{} {} Decan {roman} ({start_deg}°–{end_deg}°)",
            sign.glyph, sign.name
        ),
        subtitle: format!(
            "Chaldean Face: {chaldean_ruler} • D-3 Triplicity: {} ({})",
            d3_sign.name, d3_sign.traditional_ruler
        ),
        symbol: sign.glyph.to_string(),
        astronomy: format!(
            "Uniform 10° ecliptic segment covering {start_deg}°00′–{end_deg}°00′ {} (absolute longitude {abs_start}°–{abs_end}°, Decan #{} of 36).",
            sign.name,
            idx + 1
        ),
        astrology: format!(
            "Combines {} ({} • {}, governed by {}) with the sub-rulership of {chaldean_ruler}'s Chaldean Face and the {} Triplicity / Vedic Drekkana D-3 ({}). Planets here filter {} themes through {chaldean_ruler}'s agency.",
            sign.name,
            sign.element,
            sign.modality,
            sign.traditional_ruler,
            d3_sign.name,
            d3_sign.traditional_ruler,
            sign.name
        ),
        preparation_notes: format!(
            "Enable Zodiac Ring Style -> 36 Decans (10°) in Chart Defaults to view Chaldean ruler glyphs directly on the inner wheel ring and hover/click any 10° wedge."
        ),
        keywords: vec![
            format!("{} Decan {dec}", sign.name),
            format!("{chaldean_ruler} Face"),
            format!("{} D-3", d3_sign.name),
            sign.name.to_string(),
            "Decan".to_string(),
            "Face".to_string(),
        ],
        related_slugs: vec![
            prev_slug,
            next_slug,
            format!("kb://signs/{}", sign.slug),
            body_slug_for_name(chaldean_ruler).to_string(),
            format!("kb://signs/{}", d3_sign.slug),
            "kb://traditions/decans-faces".to_string(),
        ],
        preset_query_key: None,
        image_asset: Some(plate.image_asset.to_string()),
        nasa_id: Some(format!("PD-1824 • Urania's Mirror ({})", plate.plate_title)),
        nasa_credit: Some(format!(
            "Sidney Hall — Urania's Mirror ({}, London, 1824) • Public Domain",
            plate.plate_title
        )),
        nasa_url: Some(plate.image_source_url.to_string()),
        science_facts,
        sources: vec![
            "Firmicus Maternus — Mathesis (36 Decans)".to_string(),
            "William Lilly — Christian Astrology (Chaldean Faces)".to_string(),
            "Brihat Parashara Hora Shastra — Drekkana (D-3)".to_string(),
        ],
        deep_link_uri: make_knowledge_deep_link(&slug),
        traditions: vec![
            "hellenistic".to_string(),
            "medieval".to_string(),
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

fn build_nakshatra_article(idx: usize) -> crate::knowledge::KnowledgeArticle {
    let m = NAKSHATRA_METAS[idx];
    let slug = format!("kb://nakshatras/{}", m.slug);
    let prev_slug = format!("kb://nakshatras/{}", NAKSHATRA_METAS[(idx + 26) % 27].slug);
    let next_slug = format!("kb://nakshatras/{}", NAKSHATRA_METAS[(idx + 1) % 27].slug);

    let start_min = idx * 800;
    let end_min = (idx + 1) * 800;
    let start_deg = start_min as f64 / 60.0;
    let end_deg = end_min as f64 / 60.0;
    let span_label = format!("{} – {}", format_nak_degree(start_min), format_nak_degree(end_min));
    let sign_start = (start_min / 1800) % 12;
    let sign_end = ((end_min - 1) / 1800) % 12;

    let pada_signs: Vec<String> = (0..4)
        .map(|p| {
            let p_sign = SIGN_METAS[(idx * 4 + p) % 12];
            format!("P{}: {} ({})", p + 1, p_sign.name, p_sign.sanskrit_name)
        })
        .collect();

    let mut related_slugs = vec![
        prev_slug,
        next_slug,
        format!("kb://signs/{}", SIGN_METAS[sign_start].slug),
    ];
    if sign_end != sign_start {
        related_slugs.push(format!("kb://signs/{}", SIGN_METAS[sign_end].slug));
    }
    related_slugs.push(body_slug_for_name(m.lord).to_string());
    related_slugs.push("kb://traditions/nakshatras-lunar-mansions".to_string());
    related_slugs.push("kb://traditions/vimshottari-dasha".to_string());

    let science_facts = vec![
        ScienceFact {
            label: "Sidereal Span".to_string(),
            value: span_label.clone(),
        },
        ScienceFact {
            label: "Absolute Sidereal Arc".to_string(),
            value: format!(
                "{start_deg:.2}°–{end_deg:.2}° (Mansion #{}/27)",
                idx + 1
            ),
        },
        ScienceFact {
            label: "Vimshottari Lord".to_string(),
            value: format!("{} ({}-yr Mahadasha)", m.lord, m.vimshottari_years),
        },
        ScienceFact {
            label: "Yogatārā (Marker Star)".to_string(),
            value: m.yogatra.to_string(),
        },
        ScienceFact {
            label: "Deity & Symbol".to_string(),
            value: format!("{} • {} ({})", m.deity, m.symbol_name, m.gana),
        },
        ScienceFact {
            label: "Navamsha Padas (3°20′ ea.)".to_string(),
            value: pada_signs.join(" | "),
        },
    ];

    let key = format!("nak_{}", m.short_code.to_ascii_lowercase());
    let factoids = vec![
        bf(
            "vedic",
            &format!("{key}_jyotish"),
            &format!(
                "Deity: {} • Shakti: {} • Vimshottari: {} ({}y)",
                m.deity, m.shakti, m.lord, m.vimshottari_years
            ),
            &format!(
                "{} Navamsha (D-9) quarters: {}.",
                m.interpretation,
                pada_signs.join(" • ")
            ),
        ),
        bf(
            "astronomy",
            &format!("{key}_astro"),
            &format!("13°20′ Sidereal Sector • Yogatārā: {}", m.yogatra),
            &format!(
                "Precisely spans {span_label} along the sidereal ecliptic (360° / 27 = 13°20′ per lunar day; each Pada equals one exact ninth of a 30° Rashi = 3°20′)."
            ),
        ),
    ];

    crate::knowledge::KnowledgeArticle {
        expansion: None,
        slug: slug.clone(),
        category: "nakshatras".to_string(),
        title: format!("{} ({}) — Nakshatra #{}", m.name, m.short_code, idx + 1),
        subtitle: format!(
            "Lord: {} ({}y) • Deity: {} • {}",
            m.lord, m.vimshottari_years, m.deity, m.symbol_name
        ),
        symbol: m.short_code.to_string(),
        astronomy: format!(
            "Exact sidereal lunar mansion spanning {span_label} ({start_deg:.2}°–{end_deg:.2}° absolute sidereal longitude). Marker Yogatārā star: {}. Divided into 4 equal Padas of 3°20′ ({}).",
            m.yogatra,
            pada_signs.join(", ")
        ),
        astrology: format!(
            "{}\n\nPresiding Deity: {}. Traditional Emblem: {} (Temperament: {} Gana). Characteristic Shakti: {}.",
            m.interpretation, m.deity, m.symbol_name, m.gana, m.shakti
        ),
        preparation_notes: format!(
            "Toggle Nakshatras on PARABOLA's Circular Wheel or North/South Indian Square charts (shifted automatically by Lahiri ayanamsa on tropical charts) and click this sector or its pictogram anywhere to jump directly here."
        ),
        keywords: vec![
            m.name.to_string(),
            m.short_code.to_string(),
            m.lord.to_string(),
            m.deity.to_string(),
            m.symbol_name.to_string(),
            m.yogatra.to_string(),
            "Nakshatra".to_string(),
        ],
        related_slugs,
        preset_query_key: None,
        image_asset: Some("assets/knowledge/nasa/moon.jpg".to_string()),
        nasa_id: Some("GSFC_20171208_Archive_e000868".to_string()),
        nasa_credit: Some("NASA / Goddard Space Flight Center / LRO".to_string()),
        nasa_url: Some("https://science.nasa.gov/moon/".to_string()),
        science_facts,
        sources: vec![
            "Vedanga Jyotisha / Taittiriya Brahmana (27 Nakshatras)".to_string(),
            "Brihat Parashara Hora Shastra (Vimshottari & Navamsha Padas)".to_string(),
            "Sūrya Siddhānta (Yogatārā Junction Star Longitudes)".to_string(),
        ],
        deep_link_uri: make_knowledge_deep_link(&slug),
        traditions: vec!["vedic".to_string(), "astronomy".to_string()],
        user_tags: Vec::new(),
        factoids,
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

/// Metadata for each of the 12 astrological Houses (Hellenistic Topoi,
/// Medieval Domus, Modern Houses, and Jyotisha Bhāvas).
#[derive(Clone, Copy)]
pub struct HouseMeta {
    pub number: usize,
    pub slug: &'static str,
    pub roman: &'static str,
    pub ordinal: &'static str,
    pub ordinal_word: &'static str,
    pub sanskrit_slug: &'static str,
    pub sanskrit_iast: &'static str,
    pub devanagari: &'static str,
    pub sanskrit_alternates: &'static str,
    pub greek_slug: &'static str,
    pub greek_short: &'static str,
    pub greek_name: &'static str,
    pub latin_name: &'static str,
    pub angularity: &'static str,
    pub wsh_aspect: &'static str,
    pub joy: Option<&'static str>,
    pub ibn_ezra_score: &'static str,
    pub kalapurusha_sign: usize,
    pub vedic_classes: &'static str,
    pub purushartha: &'static str,
    pub primary_karaka: &'static str,
    pub karaka: &'static str,
    pub bhavat_bhavam: &'static str,
    pub diurnal_zone: &'static str,
    pub overview: &'static str,
    pub modern_warning: &'static str,
    pub aliases: &'static [&'static str],
}

pub const HOUSE_METAS: [HouseMeta; 12] = [
    HouseMeta {
        number: 1,
        slug: "1",
        roman: "I",
        ordinal: "1st",
        ordinal_word: "first",
        sanskrit_slug: "tanu",
        sanskrit_iast: "Tanu Bhāva",
        devanagari: "तनु भाव",
        sanskrit_alternates: "Lagna, Kalpa, Udaya, Mūrti, Ādya, Horā, Deha, Śīrṣa",
        greek_slug: "horoskopos",
        greek_short: "Horoskopos",
        greek_name: "Ὡροσκόπος (Horoskopos — Hour-Watcher / Steering Oar)",
        latin_name: "Horoscopus / Vita (Prime Angle)",
        angularity: "Angular (Kentron)",
        wsh_aspect: "Co-Present (0°)",
        joy: Some("Mercury (Horizon / Common)"),
        ibn_ezra_score: "+12 (Rank 1)",
        kalapurusha_sign: 0,
        vedic_classes: "Kendra (1,4,7,10) • Trikoṇa (1,5,9) • Viṣṇu & Lakṣmī Sthāna",
        purushartha: "Dharma",
        primary_karaka: "Sun",
        karaka: "Sun (Sūrya)",
        bhavat_bhavam: "1st from 1st = 1st (Root of the chart; also 10th from 4th, 5th from 9th)",
        diurnal_zone: "Eastern Horizon (In Whole Sign, straddles the rising degree; in quadrant divisions, begins at the mathematical Ascendant descending ~0–2h below the eastern horizon).",
        overview: "Signifies the living body, vitality, physical constitution, temperament, head, self-direction, dignity, and overall trajectory of the nativity. Because Bhāva 1 is simultaneously a Kendra (pillar of action) and a Trikoṇa (grace), fortifying the Lagna and its lord supports every other house (BPHS Ch. 11; Phaladīpikā 1.11).",
        modern_warning: "Modern astrology reads the 1st as embodied persona and existential orientation, while strictly distinguishing it from Aries/Mars ('Alphabet' conflation falsely assumes every Ascendant acts fiery).",
        aliases: &["tanu", "tanu-bhava", "lagna", "kalpa", "udaya", "murti", "adya", "hora", "deha", "horoskopos", "oiax", "vita", "asc", "ascendant"],
    },
    HouseMeta {
        number: 2,
        slug: "2",
        roman: "II",
        ordinal: "2nd",
        ordinal_word: "second",
        sanskrit_slug: "dhana",
        sanskrit_iast: "Dhana Bhāva",
        devanagari: "धन भाव",
        sanskrit_alternates: "Kuṭumba, Vāk / Vāṇī, Artha, Vitta, Kośa, Netra, Bhukti",
        greek_slug: "bios",
        greek_short: "Bios / Gate of Hades",
        greek_name: "Βίος (Bios — Livelihood) / Ἅιδου Πύλη (Gate of Hades)",
        latin_name: "Lucrum / Porta Inferni",
        angularity: "Succedent (Epanaphora)",
        wsh_aspect: "In Aversion (+30°)",
        joy: None,
        ibn_ezra_score: "+6 (Rank 7)",
        kalapurusha_sign: 1,
        vedic_classes: "Paṇaphara (2,5,8,11) • Māraka (2,7) • Parāśraya (2,12)",
        purushartha: "Artha",
        primary_karaka: "Jupiter",
        karaka: "Jupiter (Guru) • sec: Mercury (Vāṇī)",
        bhavat_bhavam: "2nd from 2nd = 3rd; 12th from the 3rd (explaining primary Māraka / death-inflicting status in BPHS Ch. 44)",
        diurnal_zone: "Lower-East quadrant below the eastern horizon (~2–4h prior to rising; diurnal motion carries bodies here upward into the 1st house).",
        overview: "Governs accumulated liquid wealth (Dhana), sustenance and diet, speech (Vāk), early family lineage (Kuṭumba), face/right eye, and movable possessions. In Hellenistic astrology its aversion (+30°) to the Ascendant earned the title Gate of Hades yet supports bodily sustenance (Bios) of the 1st.",
        modern_warning: "Modern readings emphasize self-worth, material values, and embodied resources without conflating the 2nd House itself with Taurus/Venus.",
        aliases: &["dhana", "dhana-bhava", "kutumba", "vak", "vani", "vitta", "kosha", "bios", "gate-of-hades", "lucrum"],
    },
    HouseMeta {
        number: 3,
        slug: "3",
        roman: "III",
        ordinal: "3rd",
        ordinal_word: "third",
        sanskrit_slug: "sahaja",
        sanskrit_iast: "Sahaja Bhāva",
        devanagari: "सहज भाव",
        sanskrit_alternates: "Bhrātṛ, Parākrama, Vikrama, Duścikya, Vīrya, Dhairya, Karṇa",
        greek_slug: "thea",
        greek_short: "Thea (Goddess)",
        greek_name: "Θεά (Thea — Goddess) / Ἀδελφοί (Siblings)",
        latin_name: "Dea / Fratres",
        angularity: "Cadent (Apoklima)",
        wsh_aspect: "Sinister Sextile (+60°)",
        joy: Some("Moon (Nocturnal)"),
        ibn_ezra_score: "+3 (Rank 10)",
        kalapurusha_sign: 2,
        vedic_classes: "Āpoklima (3,6,9,12) • Upacaya (3,6,10,11) • Triṣaḍāya (3,6,11)",
        purushartha: "Kāma",
        primary_karaka: "Mars",
        karaka: "Mars (Maṅgala — courage & siblings) • sec: Mercury (communication)",
        bhavat_bhavam: "3rd from 3rd = 5th; 8th from 8th (secondary house of vitality and longevity)",
        diurnal_zone: "Lower-East celestial sphere (~4–6h before rising, between the Gate of Hades and the Imum Coeli nadir).",
        overview: "Signifies courage (Parākrama), younger siblings (Bhrātṛ), self-initiative, short journeys, manual arts, writing, throat/arms/shoulders, and sacred ritual habit. Because the Moon rejoices here (Valens, Firmicus) and aspects the Ascendant by sextile, cadency softens into supportive motion; as an Upacaya house, malefics here build grit over time.",
        modern_warning: "Modern readings explore perception, daily environment, and learning style without reducing the 3rd House to Gemini or Hermes-Mercury alone.",
        aliases: &["sahaja", "sahaja-bhava", "bhratri", "bhratr", "parakrama", "vikrama", "dushchikya", "virya", "thea", "goddess", "dea"],
    },
    HouseMeta {
        number: 4,
        slug: "4",
        roman: "IV",
        ordinal: "4th",
        ordinal_word: "fourth",
        sanskrit_slug: "sukha",
        sanskrit_iast: "Sukha Bhāva",
        devanagari: "सुख भाव",
        sanskrit_alternates: "Bandhu, Mātṛ, Gṛha, Hibuka, Pātāla, Vāhana, Hṛdaya, Kṣetra",
        greek_slug: "hypogeion",
        greek_short: "Hypogeion (IC)",
        greek_name: "Ὑπόγειον (Hypogeion — Subterranean / Nadir Pivot)",
        latin_name: "Imum Coeli (IC) / Genitor",
        angularity: "Angular (Kentron)",
        wsh_aspect: "Sinister Square (+90°)",
        joy: None,
        ibn_ezra_score: "+9 (Rank 4)",
        kalapurusha_sign: 3,
        vedic_classes: "Kendra (1,4,7,10)",
        purushartha: "Mokṣa",
        primary_karaka: "Moon",
        karaka: "Moon (Candra — mother/happiness) & Mercury (education) • sec: Mars (land), Venus (vehicles)",
        bhavat_bhavam: "4th from 4th = 7th (inner domestic foundation sustains external partnerships)",
        diurnal_zone: "Lower Meridian (Nadir / IC = MC + 180°, midnight point beneath the earth where stars culminate invisibly before beginning their ascent toward the east).",
        overview: "Governs ancestral roots, landed property, dwelling (Gṛha), vehicles (Vāhana), formal learning, inner peace/heart (Sukha, Hṛdaya), and final resting conditions. Classical tradition highlights a genuine cross-cultural distinction: Hellenistic/Medieval authors assign the 4th primarily to Father and patrimony (with Mother often on the 10th), whereas Jyotisha canonically assigns Mother (Mātṛ) to the 4th (BPHS 11.5; Phaladīpikā 1.15).",
        modern_warning: "Modern psychological astrology calls the 4th the deep psychological root and private haven; avoid flattening it into 'Cancer'—a Saturn-ruled IC behaves structurally differently.",
        aliases: &["sukha", "sukha-bhava", "bandhu", "matri", "matr", "griha", "hibuka", "patala", "vahana", "hypogeion", "imum-coeli", "ic", "nadir"],
    },
    HouseMeta {
        number: 5,
        slug: "5",
        roman: "V",
        ordinal: "5th",
        ordinal_word: "fifth",
        sanskrit_slug: "putra",
        sanskrit_iast: "Putra Bhāva",
        devanagari: "पुत्र भाव",
        sanskrit_alternates: "Suta, Buddhi, Dhī, Mantra, Pūrvapuṇya, Ātmaja, Vidyā",
        greek_slug: "agathe-tyche",
        greek_short: "Agathe Tyche",
        greek_name: "Ἀγαθὴ Τύχη (Agathe Tyche — Good Fortune) / Τέκνα (Children)",
        latin_name: "Bona Fortuna / Filii",
        angularity: "Succedent (Epanaphora)",
        wsh_aspect: "Sinister Trine (+120°)",
        joy: Some("Venus (Nocturnal)"),
        ibn_ezra_score: "+7 (Rank 6)",
        kalapurusha_sign: 4,
        vedic_classes: "Trikoṇa (1,5,9) • Paṇaphara (2,5,8,11) • Lakṣmī Sthāna",
        purushartha: "Dharma",
        primary_karaka: "Jupiter",
        karaka: "Jupiter (Guru — children, wisdom, counsel)",
        bhavat_bhavam: "5th from 5th = 9th (cultivated intelligence & Pūrvapuṇya flower as grace and Dharma)",
        diurnal_zone: "Lower-West celestial quadrant (~2–4h after setting at the Descendant, sinking toward the Imum Coeli nadir).",
        overview: "Signifies progeny (Putra/Suta), discerning intellect (Buddhi/Dhī), mantra and sacred counsel, creative generation, romance, and past-life merit (Pūrvapuṇya). Casting an unbroken trine to the Ascendant and hosting Venus's nocturnal Joy (Good Fortune), it represents delight in enduring creation.",
        modern_warning: "Modern practice highlights play, creative expression, and romance without reducing the 5th House to solar Leo.",
        aliases: &["putra", "putra-bhava", "suta", "buddhi", "dhi", "mantra", "purvapunya", "atmaja", "agathe-tyche", "good-fortune", "bona-fortuna"],
    },
    HouseMeta {
        number: 6,
        slug: "6",
        roman: "VI",
        ordinal: "6th",
        ordinal_word: "sixth",
        sanskrit_slug: "ripu",
        sanskrit_iast: "Ripu / Ari Bhāva",
        devanagari: "रिपु / अरि भाव",
        sanskrit_alternates: "Ari, Śatru, Roga, Ṛṇa, Kṣata, Sevā, Vighna, Upacaya",
        greek_slug: "kake-tyche",
        greek_short: "Kake Tyche",
        greek_name: "Κακὴ Τύχη (Kake Tyche — Bad Fortune) / Σίνος (Injury)",
        latin_name: "Mala Fortuna / Valetudo",
        angularity: "Cadent (Apoklima)",
        wsh_aspect: "In Aversion (+150°)",
        joy: Some("Mars (Nocturnal)"),
        ibn_ezra_score: "+1 (Rank 12)",
        kalapurusha_sign: 5,
        vedic_classes: "Āpoklima (3,6,9,12) • Upacaya (3,6,10,11) • Duḥsthāna / Trika • Triṣaḍāya (3,6,11)",
        purushartha: "Artha",
        primary_karaka: "Mars",
        karaka: "Mars (Maṅgala — injury, battle) & Saturn (Śani — toil, chronic disease)",
        bhavat_bhavam: "6th from 6th = 11th (struggle against obstacles matures into competitive victory & gains)",
        diurnal_zone: "Sub-horizon western descent (~0–2h immediately after setting beneath the western horizon).",
        overview: "Governs acute illness (Roga), adversaries and litigation (Ripu/Śatru), debts (Ṛṇa), daily labor and subordinates (Sevā), and small animals. Cadent and in aversion (+150°) to the Ascendant—where Mars has its nocturnal Joy—this Duḥsthāna is simultaneously an Upacaya house whose difficulties yield mastery over enemies and disciplined service.",
        modern_warning: "Modern astrology emphasizes health maintenance, routines, craft discipline, and daily work without reducing the 6th to Virgo.",
        aliases: &["ripu", "ripu-bhava", "ari", "ari-bhava", "shatru", "satru", "roga", "rina", "rna", "seva", "kake-tyche", "bad-fortune", "mala-fortuna"],
    },
    HouseMeta {
        number: 7,
        slug: "7",
        roman: "VII",
        ordinal: "7th",
        ordinal_word: "seventh",
        sanskrit_slug: "kalatra",
        sanskrit_iast: "Kalatra / Yuvati Bhāva",
        devanagari: "कलत्र / युवति भाव",
        sanskrit_alternates: "Yuvati, Jāyā, Dāra, Dyūna, Jāmitra, Mada, Kāma, Astamana",
        greek_slug: "dysis",
        greek_short: "Dysis (DSC)",
        greek_name: "Δύσις (Dysis — Setting Pivot) / Γάμος (Marriage)",
        latin_name: "Occasus / Nuptiae",
        angularity: "Angular (Kentron)",
        wsh_aspect: "Opposition (180°)",
        joy: None,
        ibn_ezra_score: "+10 (Rank 3)",
        kalapurusha_sign: 6,
        vedic_classes: "Kendra (1,4,7,10) • Māraka (2,7)",
        purushartha: "Kāma",
        primary_karaka: "Venus",
        karaka: "Venus (Śukra — marriage & passion; BPHS) • Jupiter noted for husband in Bṛhat Jātaka / Phaladīpikā",
        bhavat_bhavam: "7th from 7th = 1st (the Other mirrors the Self); also 12th from the 8th (→ primary Māraka house)",
        diurnal_zone: "Western Horizon (Descendant = ASC + 180°, setting pivot where diurnal celestial motion carries bodies downward below the western horizon).",
        overview: "Signifies marriage and committed partnerships (Kalatra/Jāyā), contractual alliances, public rivals/opponents, trade, travel/residence abroad, and physical desire (Kāma). Literally 'Setting' (Dysis / Astamana) directly opposite the rising Self, making it a primary pivot alongside its secondary Māraka status (12th from 8th).",
        modern_warning: "Modern psychology reads the 7th as interpersonal projection and contractual reciprocity; avoid equating the 7th directly with Libra/Venus.",
        aliases: &["kalatra", "kalatra-bhava", "yuvati", "yuvati-bhava", "jaya", "dara", "dyuna", "jamitra", "astamana", "dysis", "occasus", "dsc", "dc", "descendant"],
    },
    HouseMeta {
        number: 8,
        slug: "8",
        roman: "VIII",
        ordinal: "8th",
        ordinal_word: "eighth",
        sanskrit_slug: "randhra",
        sanskrit_iast: "Randhra / Āyuḥ Bhāva",
        devanagari: "रन्ध्र / आयुः भाव",
        sanskrit_alternates: "Āyu / Āyuḥ, Mṛtyu, Nidhana, Chidra, Māṅgalya, Vināśa",
        greek_slug: "argos",
        greek_short: "Argos (Idle Place)",
        greek_name: "Ἀργός (Argos — Idle Place) / Ἐπικαταφορά (Decline toward Death)",
        latin_name: "Piger Locus / Mors",
        angularity: "Succedent (Epanaphora)",
        wsh_aspect: "In Aversion (-150°)",
        joy: None,
        ibn_ezra_score: "+4 (Rank 9, var. 5)",
        kalapurusha_sign: 7,
        vedic_classes: "Paṇaphara (2,5,8,11) • Duḥsthāna / Trika",
        purushartha: "Mokṣa",
        primary_karaka: "Saturn",
        karaka: "Saturn (Śani — Āyuṣkāraka, significator of longevity)",
        bhavat_bhavam: "8th from 8th = 3rd (secondary longevity pillar); also 2nd from 7th (partner's resources / joint estate)",
        diurnal_zone: "Upper-West diurnal arc (~2–4h prior to setting at the western horizon, descending after culminating).",
        overview: "Governs span of life and longevity (Āyuḥ), abrupt vulnerability or fissures (Randhra/Chidra), death and manner of passing (Nidhana), inheritance, hidden research, occult depth, and spouse's resources (Māṅgalya / 2nd from 7th). Because it stands in aversion (-150°) to the rising degree—literally declining toward the setting edge—classical texts treat it seriously while counting Saturn here as protective of lifespan.",
        modern_warning: "Modern astrology examines shared finances, deep psychological transformation, and taboo; do NOT conflate the 8th House with Scorpio/Pluto.",
        aliases: &["randhra", "randhra-bhava", "ayu", "ayus", "ayuh", "mrityu", "nidhana", "chidra", "mangalya", "argos", "epikataphora", "mors"],
    },
    HouseMeta {
        number: 9,
        slug: "9",
        roman: "IX",
        ordinal: "9th",
        ordinal_word: "ninth",
        sanskrit_slug: "dharma",
        sanskrit_iast: "Dharma / Bhāgya Bhāva",
        devanagari: "धर्म / भाग्य भाव",
        sanskrit_alternates: "Bhāgya, Guru, Pitṛ, Tapas, Śubha, Daiva, Tīrtha, Vidyā",
        greek_slug: "theos",
        greek_short: "Theos (God)",
        greek_name: "Θεός (Theos — God) / Ἀποδημία (Foreign Travel / Oracles)",
        latin_name: "Deus / Peregrinatio",
        angularity: "Cadent (Apoklima)",
        wsh_aspect: "Dexter Trine (-120°)",
        joy: Some("Sun (Diurnal)"),
        ibn_ezra_score: "+5 (Rank 8, var. 4)",
        kalapurusha_sign: 8,
        vedic_classes: "Trikoṇa (1,5,9) • Āpoklima (3,6,9,12) • Supreme Lakṣmī Sthāna",
        purushartha: "Dharma",
        primary_karaka: "Jupiter",
        karaka: "Jupiter (Guru — law, preceptor) & Sun (Sūrya — Pitṛ / father in Jyotisha)",
        bhavat_bhavam: "9th from 9th = 5th (sustained ethics & fortune bear fruit as wisdom and lineage)",
        diurnal_zone: "Upper-West diurnal arc immediately past culmination (~0–2h west of the Midheaven, 'falling away' / cadent from the zenith).",
        overview: "Signifies righteous law and ethics (Dharma), fortune and providence (Bhāgya), philosophical/scriptural wisdom, teachers (Guru), father in Jyotisha (Pitṛ — note the classical contrast with Hellenistic 4th-house Father), pilgrimage, long voyages, and divination. Despite cadency from the MC, its overcoming dexter trine (-120°) to the Ascendant and Sun's diurnal Joy make it the supreme fortune house alongside the 5th.",
        modern_warning: "Modern practice explores meaning-making, higher education, publishing, and worldviews without equating the 9th House to Sagittarius.",
        aliases: &["dharma", "dharma-bhava", "bhagya", "bhagya-bhava", "guru", "pitri", "pitr", "tapas", "shubha", "daiva", "theos", "god", "deus"],
    },
    HouseMeta {
        number: 10,
        slug: "10",
        roman: "X",
        ordinal: "10th",
        ordinal_word: "tenth",
        sanskrit_slug: "karma",
        sanskrit_iast: "Karma Bhāva",
        devanagari: "कर्म भाव",
        sanskrit_alternates: "Ājñā, Rājya, Meṣūraṇa (from Greek Mesouranema), Vyoma, Vṛtti, Kīrti, Māna",
        greek_slug: "mesouranema",
        greek_short: "Mesouranema (MC)",
        greek_name: "Μεσουράνημα (Mesouranema — Midheaven) / Πρᾶξις (Praxis)",
        latin_name: "Medium Coeli (MC) / Regnum",
        angularity: "Angular (Kentron)",
        wsh_aspect: "Dexter Square (-90°)",
        joy: None,
        ibn_ezra_score: "+11 (Rank 2)",
        kalapurusha_sign: 9,
        vedic_classes: "Kendra (1,4,7,10) • Upacaya (3,6,10,11)",
        purushartha: "Artha",
        primary_karaka: "Sun",
        karaka: "Sun, Mercury, Jupiter & Saturn (BPHS Ch. 32 assigns all four to Karma Bhāva)",
        bhavat_bhavam: "10th from 10th = 7th (public action seeks worldly counterpart and contractual alliance)",
        diurnal_zone: "Upper Meridian (Midheaven / MC, highest diurnal intersection of the ecliptic with the local meridian; varies in sign relative to the Ascendant at high latitudes).",
        overview: "Governs public vocation (Karma/Vṛtti), authority and rank (Rājya/Ājñā), reputation and renown (Kīrti/Māna), and decisive deeds in the world. Standing at the diurnal zenith and overcoming the Ascendant by a dexter square (-90°), its Sanskrit synonym Meṣūraṇa preserves a historic loan directly from Hellenistic Mesouranema.",
        modern_warning: "Modern astrology focuses on public calling and societal contribution while separating the 10th House (sign/angle) from Capricorn/Saturn.",
        aliases: &["karma", "karma-bhava", "ajna", "rajya", "meshurana", "vyoma", "vritti", "kirti", "mana", "mesouranema", "midheaven", "medium-coeli", "mc", "praxis"],
    },
    HouseMeta {
        number: 11,
        slug: "11",
        roman: "XI",
        ordinal: "11th",
        ordinal_word: "eleventh",
        sanskrit_slug: "labha",
        sanskrit_iast: "Lābha Bhāva",
        devanagari: "लाभ भाव",
        sanskrit_alternates: "Āya, Bhava, Prāpti, Siddhi, Jyeṣṭha (Elder Sibling), Mitra",
        greek_slug: "agathos-daimon",
        greek_short: "Agathos Daimon",
        greek_name: "Ἀγαθὸς Δαίμων (Agathos Daimon — Good Spirit) / Φίλοι (Friends)",
        latin_name: "Bonus Genius / Amici",
        angularity: "Succedent (Epanaphora)",
        wsh_aspect: "Dexter Sextile (-60°)",
        joy: Some("Jupiter (Diurnal)"),
        ibn_ezra_score: "+8 (Rank 5)",
        kalapurusha_sign: 10,
        vedic_classes: "Paṇaphara (2,5,8,11) • Upacaya (3,6,10,11) • Triṣaḍāya (3,6,11)",
        purushartha: "Kāma",
        primary_karaka: "Jupiter",
        karaka: "Jupiter (Guru — abundance, elder allies, fulfillment of aims)",
        bhavat_bhavam: "11th from 11th = 9th; 2nd from 10th (revenue and tangible rewards generated by career)",
        diurnal_zone: "Upper-East celestial quadrant (~2–4h east of the Midheaven, ascending steadily toward culmination).",
        overview: "Signifies income, gains and revenue (Lābha/Āya), realization of ambitions (Siddhi/Prāpti), patrons and trusted friends (Mitra), and elder siblings (Jyeṣṭha). Hosting Jupiter's diurnal Joy ('Good Spirit') while ascending toward the Midheaven and overcoming the Ascendant by sextile (-60°), it rewards sustained effort as the strongest Upacaya house.",
        modern_warning: "Modern astrology reads the 11th as communities, collective networks, and future hopes without reducing it to Aquarius/Uranus.",
        aliases: &["labha", "labha-bhava", "aya", "prapti", "siddhi", "jyeshtha", "mitra", "agathos-daimon", "good-spirit", "bonus-genius"],
    },
    HouseMeta {
        number: 12,
        slug: "12",
        roman: "XII",
        ordinal: "12th",
        ordinal_word: "twelfth",
        sanskrit_slug: "vyaya",
        sanskrit_iast: "Vyaya Bhāva",
        devanagari: "व्यय भाव",
        sanskrit_alternates: "Rihpha / Rippha (from Greek Rhiphe), Antya, Mokṣa, Śayana (Sleep), Bandhana",
        greek_slug: "kakos-daimon",
        greek_short: "Kakos Daimon",
        greek_name: "Κακὸς Δαίμων (Kakos Daimon — Bad Spirit) / Ἐχθροί (Hidden Foes)",
        latin_name: "Malus Genius / Carcer",
        angularity: "Cadent (Apoklima)",
        wsh_aspect: "In Aversion (-30°)",
        joy: Some("Saturn (Diurnal)"),
        ibn_ezra_score: "+2 (Rank 11)",
        kalapurusha_sign: 11,
        vedic_classes: "Āpoklima (3,6,9,12) • Duḥsthāna / Trika • Parāśraya (2,12)",
        purushartha: "Mokṣa",
        primary_karaka: "Saturn",
        karaka: "Saturn (Śani — solitude, hardship) • sec: Ketu (Mokṣa liberation), Venus (bed comforts)",
        bhavat_bhavam: "12th from 12th = 11th (selfless expenditure, charity, or release completes the cycle back to gain)",
        diurnal_zone: "Upper-East cadent sector immediately above the Eastern Horizon (~0–2h after having risen above the Ascendant).",
        overview: "Governs expenditure and loss (Vyaya), renunciation and final liberation (Mokṣa), secluded places (retreats, hospitals, confinement/Bandhana), sleep and bed pleasures (Śayana), and distant exile. Standing cadent and in aversion (-30°) to the Ascendant—where Saturn has its diurnal Joy—its classical Sanskrit alias Rihpha directly transliterates Hellenistic vocabulary.",
        modern_warning: "Modern psychological readings explore dreams, unconscious patterns, compassion, and retreat without conflating the 12th House with Pisces/Neptune.",
        aliases: &["vyaya", "vyaya-bhava", "rihpha", "rippha", "antya", "moksha", "shayana", "bandhana", "kakos-daimon", "bad-spirit", "malus-genius"],
    },
];

/// Resolves any canonical or alias House/Bhāva slug (`kb://houses/1`, `kb://bhavas/tanu`,
/// `kb://house/karma`, `kb://houses/horoskopos`, `parabola://v1/knowledge/houses/12th`)
/// into a 0-based house index (`0..=11`).
pub fn parse_house_slug_index(raw: &str) -> Option<usize> {
    let mut buf = String::new();
    let raw_clean = strip_kb_prefix(raw, &["houses/", "house/", "bhavas/", "bhava/"], &mut buf)?
        .replace(['_', ' '], "-");
    let mut clean = raw_clean.as_str();
    clean = clean
        .strip_prefix("house-")
        .or_else(|| clean.strip_prefix("bhava-"))
        .unwrap_or(clean);
    clean = clean
        .strip_suffix("-bhava")
        .or_else(|| clean.strip_suffix("-house"))
        .unwrap_or(clean);

    let num_str = clean
        .strip_suffix("st")
        .or_else(|| clean.strip_suffix("nd"))
        .or_else(|| clean.strip_suffix("rd"))
        .or_else(|| clean.strip_suffix("th"))
        .unwrap_or(clean);
    if let Ok(num) = num_str.parse::<usize>()
        && (1..=12).contains(&num)
    {
        return Some(num - 1);
    }

    HOUSE_METAS.iter().position(|m| {
        m.roman.eq_ignore_ascii_case(clean)
            || m.ordinal_word == clean
            || m.sanskrit_slug == clean
            || m.greek_slug == clean
            || m.aliases.contains(&clean)
    })
}

fn build_house_article(idx: usize) -> crate::knowledge::KnowledgeArticle {
    let m = HOUSE_METAS[idx];
    let sign_kp = SIGN_METAS[m.kalapurusha_sign];
    let plate = SIGN_PLATES[m.kalapurusha_sign];
    let slug = format!("kb://houses/{}", m.slug);
    let prev_slug = format!("kb://houses/{}", HOUSE_METAS[(idx + 11) % 12].slug);
    let next_slug = format!("kb://houses/{}", HOUSE_METAS[(idx + 1) % 12].slug);
    let opp = HOUSE_METAS[(idx + 6) % 12];
    let opp_slug = format!("kb://houses/{}", opp.slug);
    let joy_label = m.joy.unwrap_or("None (No Planetary Joy)");

    let mut related_slugs = vec![
        prev_slug,
        next_slug,
        opp_slug,
        body_slug_for_name(m.primary_karaka).to_string(),
        format!("kb://signs/{}", sign_kp.slug),
        "kb://traditions/annual-profections".to_string(),
        "kb://traditions/vedic-square-charts".to_string(),
    ];
    if m.joy.is_some() {
        related_slugs.push("kb://traditions/sect-hairesis".to_string());
    }

    let science_facts = vec![
        ScienceFact {
            label: "Hellenistic Angularity & Aspect".to_string(),
            value: format!("{} • {} from ASC", m.angularity, m.wsh_aspect),
        },
        ScienceFact {
            label: "Planetary Joy / Ibn Ezra".to_string(),
            value: format!("{} • Ibn Ezra Strength: {}", joy_label, m.ibn_ezra_score),
        },
        ScienceFact {
            label: "Sanskrit Bhāva & Kālapuruṣa".to_string(),
            value: format!(
                "{} ({}) • Kālapuruṣa: {} ({})",
                m.sanskrit_iast, m.devanagari, sign_kp.sanskrit_name, sign_kp.name
            ),
        },
        ScienceFact {
            label: "Vedic Class & Puruṣārtha".to_string(),
            value: format!("{} • Puruṣārtha: {}", m.vedic_classes, m.purushartha),
        },
        ScienceFact {
            label: "Naisargika Kāraka".to_string(),
            value: m.karaka.to_string(),
        },
        ScienceFact {
            label: "Bhāvāt Bhāvam (Opposite House)".to_string(),
            value: format!(
                "{} • Axis Opposite: {} House ({})",
                m.bhavat_bhavam, opp.ordinal, opp.sanskrit_iast
            ),
        },
    ];

    let key = format!("house_{}", m.slug);
    let factoids = vec![
        bf(
            "astronomy",
            &format!("{key}_astro"),
            &format!("Diurnal Sector — {} House ({})", m.ordinal, m.roman),
            m.diurnal_zone,
        ),
        bf(
            "hellenistic",
            &format!("{key}_hellen"),
            &format!("{} • {} • Joy: {}", m.greek_name, m.angularity, joy_label),
            &format!(
                "Aspect to rising degree: {}. In Annual Profections, turning toward the {} House places its domicile lord in command as Lord of the Year.",
                m.wsh_aspect, m.ordinal
            ),
        ),
        bf(
            "medieval",
            &format!("{key}_med"),
            &format!("Domus {}: {} ({})", m.roman, m.latin_name, m.ibn_ezra_score),
            &format!(
                "Medieval strength rubric (Ibn Ezra / Alcabitius): {}. {}",
                m.ibn_ezra_score, m.overview
            ),
        ),
        bf(
            "vedic",
            &format!("{key}_vedic"),
            &format!("{} ({}) • {}", m.sanskrit_iast, m.devanagari, m.purushartha),
            &format!(
                "Classical names: {}. Structural groups: {}. Naisargika Kāraka: {}. Bhāvāt Bhāvam: {}. (BPHS Ch. 11 & 32; Phaladīpikā Ch. 1 & 15; Bṛhat Jātaka 1.15.)",
                m.sanskrit_alternates, m.vedic_classes, m.karaka, m.bhavat_bhavam
            ),
        ),
        bf(
            "modern",
            &format!("{key}_mod"),
            &format!("Modern Psychological Lens & Anti-Alphabet Boundary ({})", m.ordinal),
            m.modern_warning,
        ),
    ];

    crate::knowledge::KnowledgeArticle {
        expansion: None,
        slug: slug.clone(),
        category: "houses".to_string(),
        title: format!(
            "House {} ({}) — {} • {}",
            m.roman, m.ordinal, m.sanskrit_iast, m.greek_short
        ),
        subtitle: format!(
            "{} • {} • Puruṣārtha: {} • Kāraka: {}",
            m.angularity, m.wsh_aspect, m.purushartha, m.primary_karaka
        ),
        symbol: m.roman.to_string(),
        astronomy: format!(
            "{} Note the distinction between Whole Sign Houses (where each 30° sign functions as an intact Bhāva/Topos counted from the rising sign) and quadrant house systems (Placidus, Porphyry, Śrīpati, Campanus, Regiomontanus) that subdivide the diurnal semicircle.",
            m.diurnal_zone
        ),
        astrology: format!(
            "{}\n\nGreek Topos: {} | Latin Domus: {}.\nJyotisha Class: {} | Puruṣārtha: {} | Naisargika Kāraka: {}.\nClassical Sanskrit Alternates: {}.",
            m.overview,
            m.greek_name,
            m.latin_name,
            m.vedic_classes,
            m.purushartha,
            m.karaka,
            m.sanskrit_alternates
        ),
        preparation_notes: format!(
            "Inspect any House {} planet badge in the Chart Inspector or tap 'House {}' under Details → HOUSE CUSPS to jump directly to {} ({}) or compare its {} House axis.",
            m.ordinal, m.number, m.sanskrit_iast, m.greek_short, opp.ordinal
        ),
        keywords: vec![
            format!("House {}", m.number),
            m.ordinal.to_string(),
            m.roman.to_string(),
            m.sanskrit_iast.to_string(),
            m.sanskrit_slug.to_string(),
            m.greek_short.to_string(),
            m.purushartha.to_string(),
            "House / Bhāva".to_string(),
        ],
        related_slugs,
        preset_query_key: None,
        image_asset: Some(plate.image_asset.to_string()),
        nasa_id: Some(format!("PD-1824 • Urania's Mirror ({})", plate.plate_title)),
        nasa_credit: Some(format!(
            "Sidney Hall — Urania's Mirror ({}, London, 1824; Kālapuruṣa: {}) • Public Domain",
            plate.plate_title, sign_kp.name
        )),
        nasa_url: Some(plate.image_source_url.to_string()),
        science_facts,
        sources: vec![
            "Bṛhat Parāśara Horā Śāstra (Ch. 11 Bhāva Viveka, Ch. 32 Kārakas, Ch. 44 Mārakas)".to_string(),
            "Mantreśvara — Phaladīpikā (Ch. 1 & 15) • Varāhamihira — Bṛhat Jātaka (1.15–16)".to_string(),
            "Vettius Valens — Anthology • Firmicus Maternus — Mathesis (Topoi & Joys)".to_string(),
            "Abraham Ibn Ezra — Beginning of Wisdom (Domus Strengths & Angularity)".to_string(),
        ],
        deep_link_uri: make_knowledge_deep_link(&slug),
        traditions: vec![
            "astronomy".to_string(),
            "hellenistic".to_string(),
            "medieval".to_string(),
            "vedic".to_string(),
            "modern".to_string(),
        ],
        user_tags: Vec::new(),
        factoids,
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

static SIGN_ARTICLES: OnceLock<Vec<crate::knowledge::KnowledgeArticle>> = OnceLock::new();
static DECAN_ARTICLES: OnceLock<Vec<crate::knowledge::KnowledgeArticle>> = OnceLock::new();
static NAKSHATRA_ARTICLES: OnceLock<Vec<crate::knowledge::KnowledgeArticle>> = OnceLock::new();
static HOUSE_ARTICLES: OnceLock<Vec<crate::knowledge::KnowledgeArticle>> = OnceLock::new();

pub fn sign_articles() -> &'static [crate::knowledge::KnowledgeArticle] {
    SIGN_ARTICLES.get_or_init(|| (0..12).map(build_sign_article).collect())
}

pub fn decan_articles() -> &'static [crate::knowledge::KnowledgeArticle] {
    DECAN_ARTICLES.get_or_init(|| (0..36).map(build_decan_article).collect())
}

pub fn nakshatra_articles() -> &'static [crate::knowledge::KnowledgeArticle] {
    NAKSHATRA_ARTICLES.get_or_init(|| (0..27).map(build_nakshatra_article).collect())
}

/// Returns the cached list of all 12 built-in House / Bhāva knowledgebase articles.
pub fn house_articles() -> &'static [crate::knowledge::KnowledgeArticle] {
    HOUSE_ARTICLES.get_or_init(|| (0..12).map(build_house_article).collect())
}

pub fn canonical_zodiac_slug_if_match(raw: &str) -> Option<String> {
    if let Some(i) = parse_sign_slug_index(raw) {
        return Some(format!("kb://signs/{}", SIGN_METAS[i].slug));
    }
    if let Some(i) = parse_decan_slug_index(raw) {
        return Some(format!(
            "kb://decans/{}-{}",
            SIGN_METAS[i / 3].slug,
            (i % 3) + 1
        ));
    }
    if let Some(i) = parse_nakshatra_slug_index(raw) {
        return Some(format!("kb://nakshatras/{}", NAKSHATRA_METAS[i].slug));
    }
    if let Some(i) = parse_house_slug_index(raw) {
        return Some(format!("kb://houses/{}", HOUSE_METAS[i].slug));
    }
    None
}
