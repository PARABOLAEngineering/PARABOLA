//! The 27 nakshatras: names, lords, deities and short interpretations.

#[derive(Clone, Copy, serde::Serialize)]
#[serde(rename_all = "camelCase")]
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
