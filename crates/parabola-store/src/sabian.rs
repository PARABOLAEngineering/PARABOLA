//! 360-Degree Sabian Symbols Engine & Taxonomy for PARABOLA & Laminar One SDK.
//!
//! Maps ecliptic longitudes `[0°, 360°)` onto the 360 traditional 1-indexed
//! zodiac degrees (`1° Aries` .. `30° Pisces`) using the standard ceiling
//! convention (`0°00′–0°59′59″ = 1°`, `29°00′–29°59′59″ = 30°`), alongside
//! 180° polarity axes, 5-fold cyclic structure, Chaldean decan faces, original
//! open-source PARABOLA interpretations, and verified pre-1929 Public Domain
//! astronomical plate references (*Urania's Mirror*, 1824).
//!
//! Historical note: The 360-degree symbolic cycle originated in 1925 in San Diego
//! through Marc Edmund Jones and Elsie Wheeler, and was later organized into a
//! 5-fold cyclic sequence by Dane Rudhyar (1973). All prose, titles, keywords,
//! and cues below are freshly authored original PARABOLA FOSS text.

use serde::{Deserialize, Serialize};

/// Chaldean order of the 36 decan (face) rulers, cycling from Aries 1.
pub(crate) const CHALDEAN_FACE_RULERS: [&str; 7] = [
    "Mars", "Sun", "Venus", "Mercury", "Moon", "Saturn", "Jupiter",
];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SabianSymbol {
    /// 1-based ecliptic degree index (`1..=360`).
    pub index: u16,
    /// Zero-based zodiac sign index (`0..=11`, Aries..Pisces).
    pub sign_index: u8,
    pub sign: String,
    pub sign_slug: String,
    pub sign_glyph: String,
    /// 1-based Sabian degree within sign (`1..=30`).
    pub degree: u8,
    /// Formatted label, e.g. `"15° Leo"`.
    pub label: String,
    /// Knowledgebase slug, e.g. `"kb://sabian/leo-15"`.
    pub slug: String,
    /// Inclusive lower bound in ecliptic longitude (`0.0..=359.0`).
    pub lon_start_deg: f64,
    /// Exclusive upper bound in ecliptic longitude (`1.0..=360.0`).
    pub lon_end_deg: f64,
    /// Concise original depiction of the traditional degree scene.
    pub image_title: String,
    /// Distilled 1–3 word keynote.
    pub keyword: String,
    /// Balanced/integrated expression cue.
    pub constructive: String,
    /// Overextended/imbalanced expression cue.
    pub shadow: String,
    /// Original PARABOLA degree interpretation.
    pub interpretation: String,
    /// 1-based opposite degree index (`1..=360`, `+180°`).
    pub polarity_index: u16,
    pub polarity_label: String,
    pub polarity_slug: String,
    pub polarity_image_title: String,
    pub hemicycle: String,
    pub quarter: String,
    /// 1..=24 (15° half-sign scene).
    pub scene_number: u8,
    /// 1..=72 (5° five-fold sequence group).
    pub sequence_number: u8,
    /// 1..=5 step inside each 5° group.
    pub five_fold_step: u8,
    /// `"Impulse"` | `"Contrast"` | `"Synthesis"` | `"Form"` | `"Release"`.
    pub five_fold_phase: String,
    /// 1..=3 traditional 10° decan within sign.
    pub decan: u8,
    /// Classical Chaldean planetary face ruler for this 10° decan.
    pub chaldean_face_ruler: String,
    /// Bundled Flutter asset path for the Public Domain plate.
    pub image_asset: String,
    pub image_credit: String,
    pub image_source_url: String,
    pub image_license: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartSabianPlacement {
    pub point_name: String,
    pub point_glyph: String,
    pub lon_deg: f64,
    pub formatted_lon: String,
    pub symbol: SabianSymbol,
}

#[derive(Clone, Copy)]
pub(crate) struct SignPlateMeta {
    pub name: &'static str,
    pub slug: &'static str,
    pub glyph: &'static str,
    pub image_asset: &'static str,
    pub image_source_url: &'static str,
    pub plate_title: &'static str,
}

pub(crate) const SIGN_PLATES: [SignPlateMeta; 12] = [
    SignPlateMeta {
        name: "Aries",
        slug: "aries",
        glyph: "♈",
        image_asset: "assets/knowledge/sabian/aries.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Aries_and_Musca_Borealis.jpg",
        plate_title: "Aries & Musca Borealis",
    },
    SignPlateMeta {
        name: "Taurus",
        slug: "taurus",
        glyph: "♉",
        image_asset: "assets/knowledge/sabian/taurus.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Taurus.jpg",
        plate_title: "Taurus",
    },
    SignPlateMeta {
        name: "Gemini",
        slug: "gemini",
        glyph: "♊",
        image_asset: "assets/knowledge/sabian/gemini.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Gemini.jpg",
        plate_title: "Gemini",
    },
    SignPlateMeta {
        name: "Cancer",
        slug: "cancer",
        glyph: "♋",
        image_asset: "assets/knowledge/sabian/cancer.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Cancer.jpg",
        plate_title: "Cancer",
    },
    SignPlateMeta {
        name: "Leo",
        slug: "leo",
        glyph: "♌",
        image_asset: "assets/knowledge/sabian/leo.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Leo_Major_and_Leo_Minor.jpg",
        plate_title: "Leo Major & Leo Minor",
    },
    SignPlateMeta {
        name: "Virgo",
        slug: "virgo",
        glyph: "♍",
        image_asset: "assets/knowledge/sabian/virgo.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Virgo.jpg",
        plate_title: "Virgo",
    },
    SignPlateMeta {
        name: "Libra",
        slug: "libra",
        glyph: "♎",
        image_asset: "assets/knowledge/sabian/libra.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Libra.jpg",
        plate_title: "Libra",
    },
    SignPlateMeta {
        name: "Scorpio",
        slug: "scorpio",
        glyph: "♏",
        image_asset: "assets/knowledge/sabian/scorpio.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Scorpio.jpg",
        plate_title: "Scorpio",
    },
    SignPlateMeta {
        name: "Sagittarius",
        slug: "sagittarius",
        glyph: "♐",
        image_asset: "assets/knowledge/sabian/sagittarius.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Sagittarius_and_Corona_Australis,_Microscopium,_and_Telescopium.png",
        plate_title: "Sagittarius, Corona Australis & Telescopium",
    },
    SignPlateMeta {
        name: "Capricorn",
        slug: "capricorn",
        glyph: "♑",
        image_asset: "assets/knowledge/sabian/capricorn.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Capricornus.jpg",
        plate_title: "Capricornus",
    },
    SignPlateMeta {
        name: "Aquarius",
        slug: "aquarius",
        glyph: "♒",
        image_asset: "assets/knowledge/sabian/aquarius.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Aquarius,_Piscis_Australis_%26_Ballon_Aerostatique.jpg",
        plate_title: "Aquarius & Piscis Australis",
    },
    SignPlateMeta {
        name: "Pisces",
        slug: "pisces",
        glyph: "♓",
        image_asset: "assets/knowledge/sabian/pisces.jpg",
        image_source_url: "https://commons.wikimedia.org/wiki/File:Sidney_Hall_-_Urania%27s_Mirror_-_Pisces.jpg",
        plate_title: "Pisces",
    },
];

const FIVE_FOLD_PHASES: [&str; 5] = ["Impulse", "Contrast", "Synthesis", "Form", "Release"];

#[derive(Clone, Copy)]
struct RawSabianEntry(
    &'static str, // image_title
    &'static str, // keyword
    &'static str, // constructive
    &'static str, // shadow
    &'static str, // interpretation
);

const ARIES_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Woman Emerging From Ocean Waves Guided By A Seal",
        "Emergence",
        "Uncensored instinct stepping clearly into conscious life",
        "Retreating into indistinct nostalgia before form takes hold",
        "Marks the raw threshold where undifferentiated potency takes a separate breath on dry land. Instinctive animal intelligence helps bridge ancestral depths into individual presence.",
    ),
    RawSabianEntry(
        "Comedian Mirroring The Contradictions Of A Crowd",
        "Self-Reflection",
        "Witty detachment that disarms stiff ego armor",
        "Hiding real vulnerability behind relentless mockery",
        "Truth arrives through caricature before formal philosophy can explain it. By exaggerating common habits, an observer learns to recognize both personal quirks and shared human comedy.",
    ),
    RawSabianEntry(
        "Carved Cameo Silhouette Tracing A Continent's Coast",
        "Signature Identity",
        "Grounding personal vision inside larger historical contours",
        "Mistaking local prestige for universal stature",
        "Individual outlines become legible when framed against a sweeping geographical horizon. Something intimate and finely cut mirrors the grander architecture of an entire civilization.",
    ),
    RawSabianEntry(
        "Strollers Crossing A Secluded Woodland Glade",
        "Quiet Kinship",
        "Unforced companionship away from competitive clamor",
        "Escaping civic duty into sealed-off nostalgia",
        "Early selfhood discovers nourishment through sheltered affinity rather than solitary conquest. Unspoken sympathy lets two temperaments drop public postures and rest in plain trust.",
    ),
    RawSabianEntry(
        "Triangular Emblem Mounted With Golden Wings",
        "Aspiration",
        "Lifting stubborn drive into disciplined spiritual altitude",
        "Chasing abstract ideals while neglecting bodily limits",
        "Dynamic equilibrium unites earthly stability with upward flight. Raw fire refines itself into purposeful vision when enthusiasm serves a symmetrical, enduring principle.",
    ),
    RawSabianEntry(
        "Luminous Square Blazing On A Single Boundary",
        "Focused Tension",
        "Channeling emotional intensity along one clear frontier",
        "Pressing one-sidedly until balance collapses into rigidity",
        "Power intensifies whenever diffuse impulses accept a definite border and luminous focal edge. Rather than scattering fire everywhere, passion declares itself unmistakably along one chosen line.",
    ),
    RawSabianEntry(
        "Dual Competence Mastering Two Contrasting Worlds",
        "Versatility",
        "Bridging active outward speech with inward discernment",
        "Dividing energy so thinly that neither realm deepens",
        "Growth accelerates when a person refuses false trade-offs between inner meaning and outer craft. Speaking fluent truths in two separate arenas turns potential conflict into breadth.",
    ),
    RawSabianEntry(
        "Ribboned Bonnet Fluttering Against An East Wind",
        "Receptivity",
        "Sensing coming weather and subtle cultural shifts early",
        "Reacting reflexively to every passing breeze of fashion",
        "Beneath outward charm lies sensitive antenna-like awareness of directional change. Facing the brisk eastern gale trains intuition to read currents long before crowds notice.",
    ),
    RawSabianEntry(
        "Crystal Sphere Focused By An Unblinking Seer",
        "Synthesis",
        "Discerning hidden pattern behind fragmented outer details",
        "Fixing so rigidly on omens that present choices stall",
        "Many scattered clues converge into a single transparent whole when the mind settles without bias. Clarity here comes not from frantic searching but quiet, sustained attention.",
    ),
    RawSabianEntry(
        "Scholarly Elder Translating Archaic Symbols Into Plain Light",
        "Clarification",
        "Renewing timeless principles in crisp contemporary language",
        "Clinging to pedantic jargon to guard stale authority",
        "Old patterns ask to be stripped of superstition and restated with fresh intellectual honesty. An experienced mentor translates dense tradition so newcomers can test it directly.",
    ),
    RawSabianEntry(
        "Sovereign Ruler Standing In Dignified Authority",
        "Delegated Power",
        "Exercising collective responsibility with steady composure",
        "Confusing official title with intrinsic moral infallibility",
        "Social order stabilizes around clear executive stewardship when personal vanity bows to duty. True authority earns allegiance by representing shared law cleanly rather than demanding worship.",
    ),
    RawSabianEntry(
        "Flock Of Wild Geese Carving A V Across Autumn Skies",
        "Cosmic Rhythm",
        "Aligning individual pacing with seasonal communal instinct",
        "Resisting natural cycles out of stubborn isolation",
        "Instinctive coordination lifts an entire company across vast distances with conserved effort. Taking turns at the lead point turns solitary stamina into shared aerodynamic grace.",
    ),
    RawSabianEntry(
        "Unexploded Artillery Shell Resting Quietly In Tall Grass",
        "Latent Force",
        "Respecting volatile energy until wise timing transforms it",
        "Detonating bottled frustration prematurely over minor sparks",
        "Immense pent-up charge waits beneath an ordinary landscape, demanding sober handling rather than panic. Patience and containment allow explosive tension to be defused or redirected constructively.",
    ),
    RawSabianEntry(
        "Coil Of Serpent Power Encircling Lover And Companion",
        "Vital Bond",
        "Respecting instinctual magnetism as a teacher of wholeness",
        "Playing manipulative power games inside intimate attachment",
        "Deep evolutionary energy surrounds human intimacy, asking honesty rather than naive denial. When passion is met with lucid awareness, raw compulsion matures into transformative devotion.",
    ),
    RawSabianEntry(
        "Native Weaver Carefully Looming A Ceremonial Blanket",
        "Patient Craft",
        "Building lasting warmth thread by deliberate thread",
        "Losing sight of living purpose in mechanical repetition",
        "Enduring value grows out of unhurried attention to sequence, color, and tension. Each modest pass of the shuttle contributes to an heirloom larger than fleeting impulse.",
    ),
    RawSabianEntry(
        "Woodland Sprites Dazzled Beside Sunset Water",
        "Enchantment",
        "Honoring subtle wonder in unscripted natural moments",
        "Dissolving practical accountability into idle daydream",
        "A pause beside the evening pond reveals playful layers of life invisible under harsh scrutiny. Restorative curiosity returns when striving softens into quiet observation.",
    ),
    RawSabianEntry(
        "Two Dignified Elders Sitting Together In Mutual Reserve",
        "Poise",
        "Holding high personal standards through changing social tides",
        "Guarding barren pride out of fear of ordinary warmth",
        "Restraint becomes an art form when character no longer begs applause from passing crowds. Beneath formal demeanor sits quiet self-possession forged through long fidelity to principle.",
    ),
    RawSabianEntry(
        "Open Hammock Swaying Between Porch Posts In Twilight",
        "Recovery",
        "Alternating intense enterprise with deliberate physical rest",
        "Drifting into passive drift when initiative turns demanding",
        "Sustainable pioneers know how to unhook from urgency between campaigns. Suspended between motion and stillness, the nervous system digests effort and gathers tomorrow's spark.",
    ),
    RawSabianEntry(
        "Flowing Rug Lifted Aloft By Quiet Concentration",
        "Transcendence",
        "Stepping lightly above parochial gravity through vision",
        "Detaching from concrete ground rules and ordinary logistics",
        "Imagination carries consciousness swiftly over barriers that trap literal thinking. When creative buoyancy pairs with geometric woven craft, flight remains coherent rather than erratic.",
    ),
    RawSabianEntry(
        "Youthful Wayfarer Feeding Winter Birds In Cold Sunlight",
        "Stewardship",
        "Nurturing vulnerable life quietly without seeking applause",
        "Exhausting personal reserves on indiscriminate rescues",
        "Warm generosity softens austere seasons when small gestures meet real everyday hunger. Empathy expresses itself best here through steady practical provisioning rather than grand speeches.",
    ),
    RawSabianEntry(
        "Athlete Stepping Through Ropes For Tested Combat",
        "Chivalry",
        "Meeting direct resistance fairly under clear rules",
        "Turning every minor disagreement into a brawl for dominance",
        "Courage matures when raw aggression accepts arena bounds, referees, and honest opponents. Facing equal strength tests stamina and forces vague bravado into grounded skill.",
    ),
    RawSabianEntry(
        "Open Gate Opening Onto A Wishing Fountain And Orchard",
        "Abundance",
        "Welcoming fulfillment without cynical suspicion",
        "Presuming effortless reward without cultivating the soil",
        "A threshold widens onto lush generosity after strenuous initiation. Confidence in life's fertility unlocks doorways that tight scarcity anxiety keeps bolted shut.",
    ),
    RawSabianEntry(
        "Embroidered Silk Veil Guarding Treasures In Soft Light",
        "Concealment",
        "Protecting sacred insight until genuine readiness arrives",
        "Shrouding simple accountability behind theatrical mystique",
        "Subtle discretion screens fragile meaning from clumsy public inspection. Some truths ripen in twilight shadow before stepping out into everyday daylight.",
    ),
    RawSabianEntry(
        "Window Opened Wide As Summer Breeze Swells Linen Curtains",
        "Inspiration",
        "Letting fresh atmosphere clear stagnant domestic rooms",
        "Mistaking passing exhilaration for structural commitment",
        "An unexpected breath of vitality sweeps old dust from enclosed habits. Opening boundaries invites renewal whenever complacency has sealed the house too tightly.",
    ),
    RawSabianEntry(
        "Precarious Trial Along A Split Cliffside Path",
        "Daring Balance",
        "Weighing risk realistically on a narrow double footing",
        "Courtship of unnecessary danger just to feel alive",
        "Progress occasionally narrows to a slender ledge with steep drops on either side. Calm breath and exact weight distribution accomplish what brute speed would shatter.",
    ),
    RawSabianEntry(
        "Bearer Laden With Accumulated Gifts Of Goodwill",
        "Endowment",
        "Carrying rich heritage responsibly forward into action",
        "Sagging under inherited expectations never chosen freely",
        "No individual starts wholly from zero; streams of collective trust accumulate in capable hands. Generous abundance asks discernment so surplus serves living needs cleanly.",
    ),
    RawSabianEntry(
        "Disappointed Performer Finding Freedom Beyond Lost Applause",
        "Reorientation",
        "Reclaiming inner creative standards from failed illusions",
        "Nursing chronic bitterness when outer validation stalls",
        "When an inflated plan collapses, space opens for unvarnished self-knowledge. Releasing borrowed fantasies frees creative imagination to rebuild on rock-solid footing.",
    ),
    RawSabianEntry(
        "Crowded Bleachers Roaring Across A Sunlit Field",
        "Public Momentum",
        "Rallying shared enthusiasm toward collective milestones",
        "Surrendering personal judgment to mob volume and noise",
        "Collective sentiment rises like a tidal wave, magnifying both noble vigor and blind panic. Standing amidst communal fervor requires tuning both pulse and independent conscience.",
    ),
    RawSabianEntry(
        "Choir Rising In Synchronized Polyphonic Chord",
        "Harmonic Accord",
        "Blending distinct voices into resonant unified sound",
        "Drowning eccentric honesty beneath forced conformity",
        "Many separate perspectives discover an unexpected chord larger than any solo line. Listening attentively turns competing egos into clean celestial counterpoint.",
    ),
    RawSabianEntry(
        "Ducks Gliding Calmly Across A Sheltered Park Lagoon",
        "Grounded Peace",
        "Settling smoothly into domestic rhythm after stormy beginnings",
        "Letting cozy routine extinguish outward curiosity",
        "Fiery beginnings ripen into unhurried poise when instinct finds its natural element. Moving evenly across quiet water proves maturity no longer needs endless crisis.",
    ),
];

const TAURUS_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Clear Mountain Stream Washing Polished Granite Pebbles",
        "Natural Clarity",
        "Flowing steadily toward fertile valleys without haste",
        "Wearing grooves of rigid habit into cold stone",
        "Initial impulse settles into tangible earth as gravity guides clear water downward. Patient persistence shapes stubborn rock far more deeply than sudden flood.",
    ),
    RawSabianEntry(
        "Lightning Flash Splitting An Approaching Dusk Storm",
        "Sudden Awakening",
        "Responding decisively when insight pierces heavy inertia",
        "Waiting for outer upheaval to force long-needed change",
        "Atmospheric tension discharges in one blinding illumination across darkened hills. Realization strikes swiftly through physical routine, waking dormant resources cleanly.",
    ),
    RawSabianEntry(
        "Clover Lawn Unfolding Softly Beneath Warm Steps",
        "Fertile Ease",
        "Inviting organic prosperity through patient cultivation",
        "Counting prematurely on luck without tending soil",
        "Lush growth rewards steady tending in quiet pastureland. Trust in natural timing replaces anxious scarcity with grounded resilience and simple blessing.",
    ),
    RawSabianEntry(
        "Arching Rainbow Shining Over Harvested Hills After Rain",
        "Covenant Promise",
        "Recognizing hope anchored in earthly renewal",
        "Chasing shimmering illusions while ignoring muddy boots",
        "After clearing storms, refracted color links earth and sky along a calm horizon. Visible harmony affirms that disciplined endurance leads into steady light.",
    ),
    RawSabianEntry(
        "Graveyard Widow Standing In Quiet Memory Beside Stone",
        "Enduring Fidelity",
        "Honoring past commitments while releasing sterile grief",
        "Turning mourning into permanent barricade against living",
        "Confronting loss honestly strips away trivial distractions and clarifies what truly endures. Quiet devotion honors what passed while letting today breathe cleanly.",
    ),
    RawSabianEntry(
        "Cantilevered Span Stretched Cleanly Over A Deep Gorge",
        "Civil Engineering",
        "Linking separated communities through practical design",
        "Forcing brittle shortcuts across unexamined chasms",
        "Resourceful craft overcomes stark terrain barriers through patient calculation and tensile strength. Solid engineering turns isolation into steady commerce and shared passage.",
    ),
    RawSabianEntry(
        "Village Well-Drawing Woman Welcomed Beside Ancient Stone",
        "Simple Dignity",
        "Offering honest sustenance free from social pretension",
        "Measuring self-worth strictly by hereditary status",
        "Authentic hospitality meets thirst plainly beneath ordinary midday sun. True nobility appears whenever daily labor radiates self-respect and quiet grace.",
    ),
    RawSabianEntry(
        "Log Sleigh Gliding Over Clean Unbroken Snowdrifts",
        "Forward Provision",
        "Preparing sturdy vehicles before frozen landscapes arrive",
        "Forcing warm-weather methods onto barren winter roads",
        "Smooth winter travel depends on runners built patiently during milder months. Foresight converts bleak surfaces into swift open passage.",
    ),
    RawSabianEntry(
        "Ornate Pine Tree Sparkling With Tapered Candlelight",
        "Inner Warmth",
        "Preserving bright communal joy inside darkest winter",
        "Burying living spirit under empty seasonal ornament",
        "Ceremonial light kindled inside evergreen boughs reminds a household of undefeated vitality. Beauty carefully arranged lifts spirits through lean outer weather.",
    ),
    RawSabianEntry(
        "Nurse In Crisp Uniform Serving Quietly At Dawn",
        "Practical Care",
        "Translating compassion into clean, skilled clinical service",
        "Seeking martyrdom by ignoring own physical limits",
        "Devotion gains real healing power when trained hands move steadily through routine hardship. Calm presence restores trust more deeply than frantic sympathy.",
    ),
    RawSabianEntry(
        "Gardner Kneeling Carefully To Tend Early Blossom Beds",
        "Patient Stewardship",
        "Cultivating delicate shoots with seasonal precision",
        "Impatiently uprooting seeds to check progress",
        "Mastery of living systems starts down in cool soil with steady watering and weeding. Small daily attention yields fragrance and sturdy roots over long seasons.",
    ),
    RawSabianEntry(
        "Young Pedestrians Admiring Gleaming Boutique Displays",
        "Discernment",
        "Studying quality craft and refining tangible taste",
        "Equating window glamour with inner contentment",
        "Desire wakes up to variety and material excellence along sunlit avenues. Observing what attracts the eye clarifies authentic values versus fleeting glitter.",
    ),
    RawSabianEntry(
        "Dockworker Heaving Heavy Crates Onto Timber Wagons",
        "Honest Labor",
        "Accepting tangible weight willingly to build solid livelihood",
        "Treating bodily exhaustion as proof of moral superiority",
        "Physical stamina translates raw freight into civic flow and household bread. Direct exertion clears mental cobwebs and builds earned self-reliance.",
    ),
    RawSabianEntry(
        "Fiddler Crab Scuttling Calmly Inside Tidal Pools",
        "Boundary Sense",
        "Honoring natural tides between wet impulse and dry form",
        "Freezing inside brittle defensive shell during mild weather",
        "Amphibious creatures read exact watermarks before stepping across exposed sand. Instinctive timing balances sheltered refuge with daring foraging along shifting shores.",
    ),
    RawSabianEntry(
        "Gentleman In Silk Hat Stepping Through Gusty Rain",
        "Composure",
        "Maintaining dignified inner continuity despite rough climate",
        "Rigidly keeping outdated appearances to mask insecurity",
        "True poise adjusts coat and stride without losing core direction when storms hit. Formal skill protects essential aims through noisy disruption.",
    ),
    RawSabianEntry(
        "Elderly Master Attempting To Shape Untamed Youthful Spirit",
        "Transmission",
        "Testing seasoned wisdom calmly against new energy",
        "Lecturing impatiently when fresh generations revise old forms",
        "Experience encounters vigorous novelty in uneasy dialogue between eras. Patience helps essential values survive even when clumsy early forms fail.",
    ),
    RawSabianEntry(
        "Braided Swords Clashing Across An Imaginary Threshold",
        "Contested Value",
        "Sorting true commitments out through principled debate",
        "Turning honest differences into bitter endless feuding",
        "Physical certainty eventually meets sharp conceptual challenge requiring clear defense. Wrestling calmly with opposing arguments strengthens conviction beyond inert habit.",
    ),
    RawSabianEntry(
        "Linen Laundry Bag Flapping Lightly On An Open Terrace",
        "Clearing",
        "Airing accumulated clutter until fresh fragrance returns",
        "Broadcasting private resentments onto neighborhood balconies",
        "Periodic ventilation releases stale weight trapped inside cramped cupboards. Letting clean wind sweep through routine clears mental space for new work.",
    ),
    RawSabianEntry(
        "New Mainland Rising Slowly Out Of Steaming Ocean Mist",
        "Virgin Ground",
        "Claiming unspoiled opportunity through grounded pioneering",
        "Planting chaotic clutter straight onto untouched soil",
        "Patient earth pressure eventually lifts solid strata above restless waters. Fresh territory asks humble stewardship before monuments get carved.",
    ),
    RawSabianEntry(
        "Drift Of Scattered Clouds Floating High In Pale Blue",
        "Lightness",
        "Releasing stubborn control to watch larger weather form",
        "Floating aimlessly when concrete execution calls",
        "After dense terrestrial focus, mind lifts briefly into wide atmospheric perspective. Detached observation notices vast slow currents moving above daily errands.",
    ),
    RawSabianEntry(
        "Finger Tracing Cleanly Across An Open Illustrated Volume",
        "Verification",
        "Checking living ideas against trustworthy documented precedent",
        "Swallowing authoritative print blindly without lived experience",
        "Concrete attention locates vital guidance tucked inside patient pages. Careful reading links personal curiosity to centuries of accumulated clarity.",
    ),
    RawSabianEntry(
        "White Homing Pigeon Sweeping Above Turbulent Swells",
        "Guided Instinct",
        "Trusting steady inner compass across chaotic oceans",
        "Ignoring tangible shoreline warnings on fragile wings",
        "Purposeful focus threads cleanly above churning emotional seas without losing home bearing. Persistent calm guidance locates safe land despite rough air.",
    ),
    RawSabianEntry(
        "Master Jeweler Setting Precious Stones With Fine Loupe",
        "Refinement",
        "Distilling raw ore into luminous precision and craft",
        "Perfectionism stalling generous participation in messy life",
        "Natural mineral wealth achieves lasting brilliance through patient cutting, calibration, and polish. Small exact adjustments transform common stone into enduring heirloom.",
    ),
    RawSabianEntry(
        "Rider Mounted Firmly On Bridled Horse Bearing Trophy",
        "Mastery Of Instinct",
        "Channeling fierce natural force with steady horsemanship",
        "Flaunting spoils won at the cost of ruthless strain",
        "Civilized agency celebrates disciplined partnership between calm intelligence and surging animal strength. Victory lasts when pride matures into responsible protection.",
    ),
    RawSabianEntry(
        "Neat Public Park Surrounded By Trimmed Shade Trees",
        "Civic Commons",
        "Maintaining shared beauty open calmly to every citizen",
        "Censoring wild spontaneity to guard sterile decorum",
        "Cultivated earth rises into peaceful civic heritage offering shade, bench, and breath. Ordered generosity invites neighbors to pause together without toll.",
    ),
    RawSabianEntry(
        "Troubadour Singing Beneath Moonlight Outside Stone Gables",
        "Serenade",
        "Voicing heartfelt longing cleanly with lyrical craft",
        "Repeating hollow romantic flattery by rote",
        "Tangible earth awakens to subtle resonance through music carried across quiet air. Sincere expression melts heavy stone boundaries without brute assault.",
    ),
    RawSabianEntry(
        "Aged Weaver Selling Handcrafted Beads Along Roadside Market",
        "Applied Tradition",
        "Earning honest independence through accessible folk artistry",
        "Undervaluing hard-won craft before hurried buyers",
        "Practical wisdom finds livelihood by threading modest colorful treasures into portable form. Direct exchange honors everyday beauty and seasoned persistence.",
    ),
    RawSabianEntry(
        "Mature Woman Opening Quietly To Renewed Romance",
        "Late Flowering",
        "Trusting fresh vitality well past youthful convention",
        "Suppressing genuine affection out of rigid age expectations",
        "Earth's fertility surprises cautious timetables whenever spirit remains warm and open. Ripened judgment allows joy without naive blind spots.",
    ),
    RawSabianEntry(
        "Two Grizzled Cobblers Bent Quietly Over Scuffed Boots",
        "Repair",
        "Mending worn foundations patiently so journeys continue",
        "Resisting healthy transformation by patching rotting structures",
        "Quiet benchcraft keeps travelers moving along rocky roads when flashier shops close. Respect for durable leather and stout stitching preserves trustworthy service.",
    ),
    RawSabianEntry(
        "Peacock Strutting Slowly Across Historic Terraced Lawns",
        "Culminated Splendor",
        "Presenting cultivated inheritance with unhurried dignity",
        "Drowning substance inside pompous ornamental display",
        "Accumulated patience blossoms into unmistakable elegance anchored in ancient ground. Full richness stands effortlessly visible without needing loud proclamation.",
    ),
];

const GEMINI_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Glass-Bottom Skiff Gliding Above Vibrant Coral Gardens",
        "Clear Inquiry",
        "Observing hidden ecology closely without churning up silt",
        "Floating over deep mysteries in detached tourism",
        "Curiosity awakens cleanly as intellect looks straight down into living underwater architecture. Transparency lets mind catalog rich detail without drowning in emotional flood.",
    ),
    RawSabianEntry(
        "Furtive Figure Tucking Surprises Into Wool Stockings",
        "Generous Discretion",
        "Giving quietly to nourish wonder and private delight",
        "Substituting secretive indulgence for honest communication",
        "Playful intelligence plans bright morning joy under cover of quiet midnight steps. Delight deepens whenever kindness avoids loud self-congratulation.",
    ),
    RawSabianEntry(
        "Restored Versailles Courtyard Gleaming Under Crisp Morning Sun",
        "Ordered Memory",
        "Preserving civic refinement so heritage remains intelligible",
        "Idolizing aristocratic formality at expense of living needs",
        "Symmetrical fountains and trimmed alleys encode centuries of architectural geometry. Stepping through balanced form tunes scattered thinking into disciplined clarity.",
    ),
    RawSabianEntry(
        "Holly Sprig And Mistletoe Hung Warmly Over Hearth",
        "Festive Kinship",
        "Weaving playful seasonal ritual that unites varied guests",
        "Retreating into clannish sentiment behind seasonal wreaths",
        "Winter evergreens tied over doorways invite cordial warmth inside chilly exchanges. Shared custom turns strangers into neighbors through light convivial spirit.",
    ),
    RawSabianEntry(
        "Fiery Orator Publishing Bold Pamphlets From A Press",
        "Catalytic Speech",
        "Articulating overlooked grievances in vivid memorable prose",
        "Inflaming polarization strictly for sensational spectacle",
        "Focused words acquire electric force when conviction masters the printing press. Sharp framing shakes complacent slumber and sparks brisk public debate.",
    ),
    RawSabianEntry(
        "Crews Drilling Quietly Beneath Chalk Beds For Minerals",
        "Resourceful Excavation",
        "Probing patiently past surface chatter toward solid reserves",
        "Speculating feverishly on unverified rumors",
        "Inquisitive minds dig relentlessly past obvious appearances to find hidden practical stores. Persistent method separates authentic vein from sparkling fool's gold.",
    ),
    RawSabianEntry(
        "Historic Covered Well Beside Shade Trees In Dust",
        "Community Reserve",
        "Sharing deep sustaining insights cleanly with weary passersby",
        "Hoarding vital information inside gated cliques",
        "Clean water drawn from cool limestone pockets anchors an entire town's exchange. Reliable knowledge outlives passing fashions whenever roots reach deep.",
    ),
    RawSabianEntry(
        "Industrial Walkout Gathering Quietly Outside Locked Mill Gates",
        "Collective Leverage",
        "Withholding automatic cooperation to renegotiate unfair terms",
        "Stoking bitterness when transparent dialogue could heal",
        "Organized voices stop spinning wheels until fair human conditions return to balance. Articulated solidarity proves ideas can halt giant machinery cleanly.",
    ),
    RawSabianEntry(
        "Quiver Packed Tightly With Balanced Fletched Arrows",
        "Precision Aim",
        "Preparing disciplined arguments before stepping into dispute",
        "Loosing barbed remarks recklessly at minor slights",
        "Mind equips itself carefully before entering fast competitive exchange. True preparation pairs sharp focus with clean calm release.",
    ),
    RawSabianEntry(
        "Pilot Executing A Clean Inverted Dive Above Clouds",
        "Mental Agility",
        "Testing assumptions upside down to master shifting perspectives",
        "Showboating dangerous stunts merely to rattle spectators",
        "Daring dexterity drops past comfortable horizons and trusts aerodynamic training to pull level. Controlled reversal frees thinking from stale linear tracks.",
    ),
    RawSabianEntry(
        "Untamed Frontier Town Opening Onto Raw Timber Trails",
        "Fresh Territory",
        "Pioneering blunt honest exchange where manners remain open",
        "Mistaking lawless bluster for courageous independence",
        "New ground strips away polished social etiquette and exposes raw initiative. Clarity here travels fast between direct deeds and candid speech.",
    ),
    RawSabianEntry(
        "Sharp-Witted Newcomer Defying Polite Salon Conventions",
        "Candid Disruptor",
        "Naming obvious truths timid politeness sweeps under rugs",
        "Confusing contrarian rudeness with genuine insight",
        "Unfiltered honesty cracks stiff air inside stale meeting halls. Fresh perspective wakes sleeping intellect even as startled orthodoxy bristles.",
    ),
    RawSabianEntry(
        "Master Pianist Poised Above Concert Ivory Keys",
        "Virtuoso Craft",
        "Expressing nuanced feeling through years of rhythmic study",
        "Prioritizing dazzling technical speed over heartfelt tone",
        "Disciplined fingers channel turbulent emotion into luminous architecture across eighty-eight keys. Mastery unifies instant intuition with patient daily scales.",
    ),
    RawSabianEntry(
        "Whispered Telegraph Wire Bridging Distant Continents",
        "Instant Link",
        "Communicating essential meaning across wide separation",
        "Overloading attention with breathless fragmented gossip",
        "Thought leaps past mountains along humming copper threads in clean coded pulses. Concise precision ensures distant minds understand each other immediately.",
    ),
    RawSabianEntry(
        "Two Friends Conversing Earnestly Across Dutch Half-Doors",
        "Neighborhood Exchange",
        "Building solid mutual understanding over ordinary thresholds",
        "Whispering half-truths safely behind domestic partitions",
        "Curiosity bridges domestic privacy and open street life along warm sunlit woodwork. Unhurried talk weaves small local threads into steady civic cohesion.",
    ),
    RawSabianEntry(
        "Passionate Suffragist Addressing Crowds From Wooden Box",
        "Civic Voice",
        "Championing excluded voices steadily beneath skeptical stares",
        "Turning righteous advocacy into shrill self-righteous preaching",
        "Everyday citizens claim space inside public square when conviction refuses polite silence. Spoken clarity turns private frustration into visible historical movement.",
    ),
    RawSabianEntry(
        "Youthful Mind Outgrowing Adolescent Daydreams Into Study",
        "Intellectual Ripening",
        "Translating sprawling wonder into coherent disciplined questions",
        "Trivializing early warmth in haste to sound worldly",
        "Growth gently folds naive romance into steadier analytical capacity. Retaining curiosity while sharpening discernment prevents dry cynicism.",
    ),
    RawSabianEntry(
        "Bilingual Scholars Translating Scripts At Twin Oak Desks",
        "Cross-Pollination",
        "Connecting distinct idioms without flattening either heritage",
        "Spreading superficial chatter across incompatible contexts",
        "Fluent comparison unlocks nuances invisible inside any single tongue. Careful translation reveals common humanity running beneath varied dialects.",
    ),
    RawSabianEntry(
        "Archivist Cataloging Rare Folios Inside Tall Alcoves",
        "Living Memory",
        "Preserving diverse recorded wisdom cleanly for future inquiry",
        "Hiding safely inside dusty footnotes instead of acting",
        "Long rows of bound experience compress centuries of trial and error into reachable order. Patient indexing allows fresh seekers to stand steadily on giants' shoulders.",
    ),
    RawSabianEntry(
        "Bustling City Cafeteria Offering Diverse Plates On Trays",
        "Plural Choice",
        "Sampling broad civic variety cleanly without rigid snobbery",
        "Scattering appetite across fleeting distractions without nourishment",
        "Urban abundance lays contrasting flavors side by side under bright overhead lamps. Healthy discernment chooses what truly feeds active work.",
    ),
    RawSabianEntry(
        "Crowded Labor Assembly Debating Fair Wages In Daylight",
        "Collective Bargaining",
        "Transforming chaotic strain into structured civic negotiation",
        "Inflaming angry factions beyond workable compromise",
        "Passionate needs learn organized voice inside noisy union chambers. Constructive speech channels raw urgency into durable working agreements.",
    ),
    RawSabianEntry(
        "Harvest Folk Dancers Whirling Inside Lantern-Lit Barn",
        "Earthy Celebration",
        "Balancing brisk mental study with jubilant bodily rhythm",
        "Drowning clear discernment in heedless seasonal excess",
        "Laughter and rhythmic fiddle tunes knit hard-working neighbors back into easy affection. Joyous release refreshes minds stiffened by steady ledger work.",
    ),
    RawSabianEntry(
        "Three Young Fledglings Perched Quietly Inside High Nest",
        "Shared Readiness",
        "Testing emerging ideas safely among supportive peers",
        "Echoing nestmates timidly without venturing independent flight",
        "Budding concepts gain balance along lofty branches before meeting open wind. Complementary instincts practice coordination inside sheltered heights.",
    ),
    RawSabianEntry(
        "Skaters Carving Crisp Figure-Eights Over Frozen Creek",
        "Graceful Restraint",
        "Turning frigid constraints into brisk geometric poise",
        "Skating recklessly across thin spring ice for cheap thrills",
        "Hard winter stillness becomes a clean mirror for agile footwork and balance. Crisp patterns prove discipline can dance inside tight boundaries.",
    ),
    RawSabianEntry(
        "Gardener Pruning Tall Boxwood Hedges With Crisp Shears",
        "Editorial Clarity",
        "Cutting away sprawling excess so core structure shines",
        "Snipping living spontaneity into sterile rigid blocks",
        "Vigorous shoots thrive best once disciplined shaping lets sunlight reach interior wood. Clean editing turns rambling thoughts into memorable crisp lines.",
    ),
    RawSabianEntry(
        "Frost Etching Delicate Fern Fronds Across Glass Panes",
        "Subtle Geometry",
        "Noticing quiet crystalline beauty inside austere conditions",
        "Locking warmth behind icy intellectual detachment",
        "Still winter air arranges hidden vapor into intricate botanical lacework overnight. Quiet attention reveals orderly brilliance even in sparse light.",
    ),
    RawSabianEntry(
        "Romani Traveler Emerges Smiling From Canvas Caravan",
        "Fluid Horizon",
        "Crossing parochial borders lightly with adaptable skills",
        "Drifting perpetually to avoid deep local accountability",
        "Wide roadways remind settled towns that freedom breathes outside fenced parishes. Portable wisdom thrives by trading craft, music, and fresh perspective.",
    ),
    RawSabianEntry(
        "Community Offering Clean Verdict After Fair Hearing",
        "Shared Conscience",
        "Accepting constructive societal feedback with open poise",
        "Grovelling before crowd approval or deflecting earned critique",
        "Individual ingenuity earns lasting standing through transparent civic accountability. Clean standing rests neither on arrogance nor submission, but honest mutual respect.",
    ),
    RawSabianEntry(
        "Spring Songbird Singing From Early Blossoming Bough",
        "Heraldic Clarity",
        "Naming fresh seasonal turns before hesitant crowds awaken",
        "Chirping shallow optimism over unhealed winter damage",
        "Clear treble notes cut across cool morning mist to mark shifting time. Spontaneous voice celebrates renewal simply because season demands sound.",
    ),
    RawSabianEntry(
        "Tanned Bathing Contestants Parading Past Boardwalk Judges",
        "Playful Display",
        "Presenting vitality cleanly amidst lively public comparison",
        "Reducing complex human worth to fleeting surface novelty",
        "Sunlit vitality invites good-natured showcase where presence sparkles openly. Light confidence remembers life exceeds trophies won on summer sand.",
    ),
];

const CANCER_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Sailors Raising A Fresh Banner From Anchored Harbor Vessel",
        "Committed Loyalty",
        "Declaring chosen emotional allegiance openly before embarking",
        "Switching tribal banners reactively out of passing insecurity",
        "Heart steps past restless curiosity into conscious belonging aboard a manned vessel. Hoisting clear colors signals readiness to stand by trusted shipmates.",
    ),
    RawSabianEntry(
        "Driver Halting Before Wide Stretches Of Unmarked Mesa",
        "Spacious Stillness",
        "Taking quiet emotional measure before crossing unfamiliar expanse",
        "Stalling endlessly out of fear of leaving comfortable fences",
        "Consciousness rests peacefully overlooking enormous sunlit canyons far from bustling trade routes. Quiet scale restores perspective when personal worries grew loud.",
    ),
    RawSabianEntry(
        "Arctic Explorer Guiding Shaggy Sled Dogs Across Frozen Wastes",
        "Resilient Grit",
        "Pairing steady instinct with disciplined endurance under cold skies",
        "Driven blindly through barren frost long after mission fades",
        "Warm blood pulses fiercely across quiet white expanses toward distant bearings. Loyal companionship between human will and animal endurance conquers stark loneliness.",
    ),
    RawSabianEntry(
        "Household Cat Arguing Fiercely With A Wily Field Mouse",
        "Self-Justification",
        "Examining hidden motives honestly instead of bargaining with appetite",
        "Masking raw self-interest behind clever domestic excuses",
        "Inner instinct debates calmly across cozy rug shadows over natural appetites. Honest awareness accepts instinctive nature without wrapping it in theatrical alibis.",
    ),
    RawSabianEntry(
        "Fast Speedster Racing Beside Thundering Steam Locomotive",
        "Reckless Challenge",
        "Measuring bold personal spirit against monumental collective forces",
        "Chasing catastrophic thrills purely to prove defiance",
        "Audacious impulse tests quick reflexes directly alongside industrial fate. True courage knows when daring sharpens life and when stubborn rivalry courts wreck.",
    ),
    RawSabianEntry(
        "Flock Of Plump Game Birds Feathering Spring Mud Nests",
        "Nesting Care",
        "Building sheltered foundations conscientiously for emerging life",
        "Over-insulating life so thoroughly that venture stops",
        "Instinctive diligence weaves twigs and reeds along quiet marsh banks before storms return. Patient domestic investment nurtures delicate growth unseen by passing eyes.",
    ),
    RawSabianEntry(
        "Spirited Woodland Fairies Dancing Inside Moonlit Dew Rings",
        "Invisible Nurture",
        "Trusting quiet subtle energies restoring weary fields overnight",
        "Chasing escapist daydreams rather than tending real households",
        "Lunar light wakes tender enchantment across damp midnight clover. Gentle renewal often arrives during unguarded rest rather than clenched striving.",
    ),
    RawSabianEntry(
        "Rabbits Dressed In Evening Coats Practicing Upright Poise",
        "Imitative Growth",
        "Learning civilized poise step by playful developmental step",
        "Replacing genuine temperament permanently with borrowed polish",
        "Naive instinct rehearses refined manners patiently inside woodland twilight. Observing elders gently prepares young spirit for broader public halls.",
    ),
    RawSabianEntry(
        "Small Sunlit Girl Reaching Gently Toward Shiny Goldfish",
        "Pure Wonder",
        "Meeting unfamiliar beauty with candid affectionate curiosity",
        "Trying clumsily to possess wild vitality inside tight palms",
        "Glass bowls hold shimmering miniature galaxies beside bright morning sills. Innocent attention bridges separate kingdoms cleanly when gentleness leads.",
    ),
    RawSabianEntry(
        "Raw Faceted Diamond Resting Beneath Master Artisan Chisel",
        "Refined Integrity",
        "Allowing seasoned pressure to reveal crisp internal brilliance",
        "Shrinking from constructive pruning out of brittle pride",
        "Slow geological force sleeps inside unpolished stone until decisive blows unlock inner rays. Precision frees beauty already concealed inside dense earth.",
    ),
    RawSabianEntry(
        "Street Jester Mocking Pompous Officials Before Laughing Crowd",
        "Corrective Humor",
        "Bursting inflated dignity with harmless piercing levity",
        "Souring cheerful satire into cruel vindictive cynicism",
        "Playful exaggeration exposes stiff hypocrisy instantly on busy sidewalks. Healthy affection can laugh at cherished roles without shattering kinship.",
    ),
    RawSabianEntry(
        "Nursemaid Cradling An Unusual Infant In Quiet Devotion",
        "Fated Stewardship",
        "Tending rare emerging gifts faithfully without full comprehension",
        "Projecting grand personal vanity onto vulnerable dependents",
        "Quiet affection shelters unorthodox potential whose trajectory outstrips family precedent. Humble protection lets unfamiliar greatness take root without coercion.",
    ),
    RawSabianEntry(
        "Hand Opened With Slightly Flexed Thumb Showing Willing Steadiness",
        "Grounded Grip",
        "Uniting delicate sensitivity with reliable executive resolve",
        "Bending supple strength toward petty possessive control",
        "Line and tendon reveal an unforced readiness to hold, shape, and steady life's clay. Quiet inner poise turns empathy from fragile wish into steadfast character.",
    ),
    RawSabianEntry(
        "Aged Seer Gazing Deeply Into Starless Northern Horizon",
        "Timeless Anchor",
        "Orienting personal emotion around enduring universal principles",
        "Freezing present warmth in bleak melancholic brooding",
        "Calm eyes read vast enduring geometry past shifting domestic seasons. Ancestral stillness grants clear bearing whenever daily drama churns.",
    ),
    RawSabianEntry(
        "Festive Companions Sharing Richly Laden Harvest Banquet",
        "Warm Abundance",
        "Digesting shared blessings warmly inside grateful companionship",
        "Turning celebratory nourishment into dull heavy excess",
        "Full platters gather kindred spirits around timber boards after honest season labor. Shared delight confirms work bears sweet tangible fruit.",
    ),
    RawSabianEntry(
        "Man Studying Mandala Scrolls Before A Sheltered Hearth",
        "Reflective Integration",
        "Connecting outer family struggles cleanly to inward geometry",
        "Dissecting living feelings inside sterile intellectual boxes",
        "Focused contemplation spreads symmetrical patterns across a quiet table at dusk. Ordered symbolism harmonizes swirling memories into composed selfhood.",
    ),
    RawSabianEntry(
        "Germs And Blossom Unfolding Slowly From Dark Rich Kernel",
        "Organic Unfoldment",
        "Respecting quiet multi-stage maturation over hurried growth",
        "Tearing fragile petals open before roots anchor down",
        "Every complex destiny sleeps compactly inside a single sealed seed. Patient warmth draws stem, leaf, and crown sequentially into light.",
    ),
    RawSabianEntry(
        "Flock Of Hens Pecking Cheerfully Around Sun-Drenched Yard",
        "Maternal Provision",
        "Finding daily abundance through alert down-to-earth care",
        "Scattering calm attention across noisy minor domestic fusses",
        "Simple domestic vigilance nurtures young brood patiently beside warm barnyard dust. Grounded tenderness knows consistent small feedings outweigh grand gestures.",
    ),
    RawSabianEntry(
        "Venerable Cleric Blessing Simple Bands Before Altar Rail",
        "Sanctified Commitment",
        "Honoring durable covenant bonds inside shared community witness",
        "Binding dead convention round spirit after love has grown",
        "Quiet vows link private devotion cleanly with ancestral continuity. Honest ceremony seals heartfelt promises against casual neglect.",
    ),
    RawSabianEntry(
        "Gondoliers Singing Barcarolles Across Dusk-Lit Canal Lanterns",
        "Cultural Heritage",
        "Drawing living romance effortlessly from deep communal roots",
        "Performing nostalgia mechanically for careless onlookers",
        "Warm oars dip in slow cadence beneath shadowed balconies along mirrored stone. Ancestral melody softens loneliness into graceful belonging.",
    ),
    RawSabianEntry(
        "Leading Diva Singing Pure Aria Across Full Opera Tier",
        "Emotional Magnanimity",
        "Pouring seasoned feeling generously across receptive crowds",
        "Dramatizing every personal bruise for constant ovation",
        "Cultivated breath carries deep private passion straight into shared collective catharsis. Generous artistry turns personal longing into luminous refuge.",
    ),
    RawSabianEntry(
        "Woman Waiting Calmly On Sunlit Jetty For Expected Schooner",
        "Steady Hopefulness",
        "Holding faithful emotional horizon clean through quiet waiting",
        "Wasting present vitality pining endlessly for imagined rescues",
        "Salt breeze lifts white skirts beside weathered pilings as horizon clears. Patient devotion trusts distant timing while keeping feet planted on solid timber.",
    ),
    RawSabianEntry(
        "Focused Scholars Debating Rare Manuscripts In Lamplit Study",
        "Thoughtful Kinship",
        "Blending warm fellowship smoothly with rigorous inquiry",
        "Splitting hairs inside insular salons cut off from daily life",
        "Kindred minds gather respectfully beneath amber lamps to weigh clear ideas. Shared curiosity warms pure intellect into durable friendship.",
    ),
    RawSabianEntry(
        "Woman And Two Companions Looking Seaward From High Cliff",
        "Expanded Horizon",
        "Balancing loyal domestic warmth with wide speculative vision",
        "Turning aloof contemplation into cold detachment from love",
        "Three perspectives stand shoulder to shoulder above rhythmic coastal breakers. Shared awe widens family bonds outward past fenced backyard horizons.",
    ),
    RawSabianEntry(
        "Mentor Gently Resting Hand Across An Upright Shoulder",
        "Quiet Transmission",
        "Passing earned stability downward with unassuming grace",
        "Pressuring juniors quietly to mirror past personal choices",
        "Strength communicates cleanly without long speeches through steady encouraging presence. Trust passes from seasoned heart to unfolding resolve.",
    ),
    RawSabianEntry(
        "Guests Unpacking Trunks Inside A Gracious Private Library",
        "Cultural Refuge",
        "Cultivating refined taste and warm civic hospitality seamlessly",
        "Shielding elitist habits behind courteous silver manners",
        "Bound leather volumes line tall walls welcoming weary travelers cleanly from dusty highways. Generous cultivation turns privilege into shared quiet beauty.",
    ),
    RawSabianEntry(
        "Wild Mountain Gale Sweeping Canyon Pines Before Clearing Rain",
        "Elemental Release",
        "Allowing honest cathartic pressure to sweep stagnant valleys clean",
        "Indulging melodramatic storms that batter loyal shelter",
        "Bent evergreens groan willingly until choked dry gorges drink rushing rain. Ferocious honesty clears stifled atmosphere so new clarity takes hold.",
    ),
    RawSabianEntry(
        "Native Guide Introducing Her Children Cleanly To Tribal Elders",
        "Living Lineage",
        "Weaving emerging individuality naturally into honored tradition",
        "Using ancestral expectations to muzzle fresh young talent",
        "Steady bridges join ancient wisdom directly onto nimble modern steps. Belonging nurtures confidence when heritage empowers rather than cages.",
    ),
    RawSabianEntry(
        "Twin Muse Drawing Water Silently From Classical Spring",
        "Inspiring Source",
        "Balancing rational judgment cleanly with poetic intuition",
        "Romanticizing melancholy until practical agency evaporates",
        "Cool water reflects twin expressions equally above worn marble steps. Harmonious perception marries crisp weight and buoyant grace.",
    ),
    RawSabianEntry(
        "Descendants Honoring Revolutionary Ancestors In Civic Hall",
        "Grateful Stewardship",
        "Building living equity worthy of hard-won ancestral sacrifice",
        "Preening lazily on inherited laurels while civic virtue rots",
        "Generations gather calmly beside framed portraits to renew public integrity. Deep family pride shines truest when it serves today's common good.",
    ),
];

const LEO_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Radiant Surge Of Sunlight Warming Bold Direct Resolve",
        "Vital Radiance",
        "Channeling fierce heart energy constructively into clear expression",
        "Boiling over into stubborn vanity at minor resistance",
        "Heart steps proudly onto open stage bathed in full noon light. Clear creative fire shines cleanly when courage sheds nervous hesitation.",
    ),
    RawSabianEntry(
        "Outbreak Of Youthful Mumps Keeping Friends Together Indoors",
        "Shared Vulnerability",
        "Discovering resilient mutual affection through common awkwardness",
        "Spreading private panic faster than genuine remedies",
        "Shared temporary confinement turns petty rivalries into hearty sympathetic camaraderie. Common human fragility dissolves cold pretense swiftly.",
    ),
    RawSabianEntry(
        "Seasoned Woman Bobbing Crisp Hair In Fresh Modern Cut",
        "Autonomous Renewal",
        "Declaring clean self-authorship at any life chapter boldly",
        "Chasing superficial style changes to cover hollow dissatisfaction",
        "Decisive shears sweep dated expectations straight onto barber tile. Inner vitality radiates timeless dignity when choices express living spirit.",
    ),
    RawSabianEntry(
        "Festive Man In Evening Dress Balancing Rare Hunting Trophy",
        "Balanced Civilization",
        "Harmonizing refined courtesy calmly with untamed primal vigor",
        "Flaunting social conquest superficially before admiring guests",
        "Tamed appetite and formal elegance share the same bright banquet table comfortably. Mature poise honors animal vitality without surrendering moral craft.",
    ),
    RawSabianEntry(
        "Chiseled Rock Cliffs Guarding Lush Coastal Glacier Valley",
        "Enduring Strength",
        "Holding timeless granite form calmly against swift currents",
        "Hardening protective pride into stubborn stone immobility",
        "Towering ancient ridges frame roaring waters cleanly without fear of erosion. Deep structural confidence endures changing seasons peacefully.",
    ),
    RawSabianEntry(
        "Dated Gentlewoman Beside Vibrant Modern Youth On Avenue",
        "Intergenerational Shift",
        "Recognizing emerging vigor graciously across shifting eras",
        "Clinging bitterly to faded fashions while condemning change",
        "Contrasting silhouettes measure living history effortlessly beneath sunny trees. Respect bridges styles whenever heart values vitality over costume.",
    ),
    RawSabianEntry(
        "Midnight Constellation Sparkling Clear Above Dark Plains",
        "Eternal Order",
        "Anchoring dramatic creative fire inside lucid celestial geometry",
        "Losing sight of real neighbors while staring solely upward",
        "Vast diamond patterns outshine fleeting theatrical spotlights across night prairies. Steady cosmic proportion keeps bold human enterprise sane and luminous.",
    ),
    RawSabianEntry(
        "Passionate Radical Stirring Open Crowds On Public Steps",
        "Social Conviction",
        "Championing overdue reform directly with fearless urgency",
        "Inflaming destructive resentment to disguise personal frustration",
        "Courageous voice challenges stale institutions cleanly under open sky. Authentic fire aims at genuine emancipation rather than noisy demolition.",
    ),
    RawSabianEntry(
        "Master Glassblower Shaping Glowing Amber Vase By Breath",
        "Creative Precision",
        "Molding molten passion carefully into luminous functional beauty",
        "Letting fragile ego heat shatter brittle first forms",
        "Timed exhale breathes balanced curves straight into blazing silica along slender pipes. Inspiration endures whenever craft disciplines raw fire patiently.",
    ),
    RawSabianEntry(
        "Morning Dew Gleaming Across Fresh Meadows At First Sun",
        "Pure Refreshment",
        "Waking cleanly into gratitude after dark emotional trials",
        "Waiting idly for miraculous renewal while neglecting daily toil",
        "Countless cool droplets hold miniature golden suns across hushed dawn blades. Subtle quiet lucidity rewards eyes tuned gently to fresh beginnings.",
    ),
    RawSabianEntry(
        "Children Playing Joyfully On Swing Hung From Ancient Oak",
        "Grounded Buoyancy",
        "Blending soaring delight smoothly with deep ancestral roots",
        "Treating serious obligations as disposable playground swings",
        "Sturdy aged branches lift carefree laughter rhythmically toward summer canopy. Deep stability enables real play without risking reckless fall.",
    ),
    RawSabianEntry(
        "Lantern-Lit Lawn Gala Brightening Warm Twilight Hospitality",
        "Convivial Grace",
        "Sharing mature refinement effortlessly under soft summer skies",
        "Hiding empty gossip and envy behind glittering garden bulbs",
        "Colored lanterns ring long white tables as seasoned neighbors toast cleanly. Generous warmth transforms etiquette into living kindness.",
    ),
    RawSabianEntry(
        "Grizzled Sea Captain Rocking Quietly On Porch Above Tide",
        "Seasoned Peace",
        "Translating stormy adventures calmly into quiet local wisdom",
        "Drifting into endless yarns to avoid present engagement",
        "Weathered hands rest easily on polished cedar arms facing salty noon horizon. Deep earned confidence speaks gently without shouting over crashing surf.",
    ),
    RawSabianEntry(
        "Cherished Spirit Seeking Fresh Form Inside Living Community",
        "Incarnating Gift",
        "Grounding subtle inspirations tangibly through open earthly love",
        "Demanding effortless perfection before committing heart into life",
        "Intangible beauty presses warmly against material thresholds asking open entry. Willingness to engage imperfect reality lets inspiration blossom.",
    ),
    RawSabianEntry(
        "Festive Pageant Rolling Proudly Through Crowded Avenue",
        "Collective Joy",
        "Uniting individual flair joyfully inside bright communal festival",
        "Chasing hollow parade applause while starving silent craft",
        "Brassed horns, painted banners, and rhythmic steps celebrate shared pride openly under noon sun. True splendor lifts onlookers into equal vibrant dignity.",
    ),
    RawSabianEntry(
        "Golden Dawn Breaking Cleanly Over Quiet Mountain Storm",
        "Lucid Renewal",
        "Trusting radiant calm emerging cleanly past dark conflict",
        "Suppressing storm signals prematurely behind forced cheerful smiles",
        "Soft rose gold floods wet pines as thunder recedes slowly eastward. Courageous hearts emerge clarified after weathering honest tempests.",
    ),
    RawSabianEntry(
        "Volunteer Amateur Choir Singing Heartily In Country Chapel",
        "Sincere Devotion",
        "Offering honest unpolished gifts cleanly toward shared spirit",
        "Mistaking shrill emotional force for refined artistry",
        "Neighborhood voices braid warm imperfect harmony down bright timber aisles. Devoted heart transforms modest talent into deep authentic sanctuary.",
    ),
    RawSabianEntry(
        "Chemist Explaining Molecular Alchemy Before Rapt Studio Circle",
        "Living Synthesis",
        "Illuminating hidden natural laws clearly with enthusiastic rigor",
        "Intoxicated with technical jargon instead of shared insight",
        "Sparkling flasks and glowing charts reveal invisible order uniting all matter cleanly. Inspired pedagogy makes rigorous truth leap straight off chalkboards.",
    ),
    RawSabianEntry(
        "Festive Boaters Cruising Calm Cove Under Late Summer Sun",
        "Easy Vitality",
        "Sharing bright leisure harmoniously after solid work stretches",
        "Treating ongoing adult commitments as endless carefree cruises",
        "Bright hulls glide past sunlit coves while music drifts lightly over cool ripples. Shared recreation deepens companionship cleanly without forced effort.",
    ),
    RawSabianEntry(
        "Ancestral Dancers Greeting Rising Solstice Dawn Together",
        "Solar Continuity",
        "Honoring timeless natural light through united ceremonial rhythm",
        "Clinging defensively to rigid rites severed from living joy",
        "Steady drums summon crimson horizon cleanly over high mesas. Rejoicing alongside elemental cycles restores effortless awe and grounding.",
    ),
    RawSabianEntry(
        "Excited Flock Crowding Forward For Morning Grain Broadcast",
        "Eager Vitality",
        "Channeling brisk enthusiasm toward clear constructive nourishment",
        "Scrambling blindly into shallow collective mania over crumbs",
        "Wingbeats rise hurriedly across sunny gravel whenever generous hands scatter seed. Sharp instinct learns swiftly where real sustenance waits.",
    ),
    RawSabianEntry(
        "Homing Dove Alighting Softly Bearing Coded Scroll",
        "Inspired Messenger",
        "Delivering lucid guidance gently right across long turmoil",
        "Trusting every glowing impulse without verifying ground facts",
        "Gentle wings settle quietly beside stone sills carrying longed-for clarity across storms. Receptive calm recognizes decisive signs immediately.",
    ),
    RawSabianEntry(
        "Fearless Bareback Rider Mastering Three Cantering Steeds",
        "Integrated Agility",
        "Harmonizing diverse instincts through focused central balance",
        "Overreaching recklessly through flashy spectacle past real stamina",
        "Agile poise unifies swirling motion underneath upright luminous equilibrium. Mastery commands complex forces effortlessly through serene timing.",
    ),
    RawSabianEntry(
        "Contemplative Yogi Seated Calmly With Untangled Hair",
        "Inward Autonomy",
        "Prioritizing luminous clarity well past fleeting social polish",
        "Neglecting basic practical care to display eccentric piety",
        "Centered presence radiates quiet magnetism untethered from anxious grooming or fashion. Wholehearted sincerity commands immediate dignity anywhere.",
    ),
    RawSabianEntry(
        "Steadfast Camel Crossing Expansive Sunlit Desert Dunes",
        "Self-Contained Endurance",
        "Sustaining bold purpose calmly across sparse demanding stretches",
        "Marching stubbornly alone past genuine friendly oasis shelter",
        "Steady stride carries precious reserves safely across glowing horizon waves. Deep inner buoyancy conquers thirst without loud complaint.",
    ),
    RawSabianEntry(
        "Prism Rainbow Gleaming Through Fine Mist Above Cataract",
        "Unified Radiance",
        "Translating chaotic intensity swiftly into ordered lucid spectrum",
        "Gazing mesmerized at dazzling illusions while footing slips",
        "Pure sunlight fractures cleanly into ordered jewel bands above roaring spray. Calm focus harvests sublime clarity out of raw turbulent motion.",
    ),
    RawSabianEntry(
        "Fresh Coral Dawn Glow Illuminating Sleeping Peaks First",
        "Visionary Foresight",
        "Welcoming emerging clarity long before shadowed valleys stir",
        "Lording premature insights haughtily over slower neighbors",
        "High alpine summits catch clear crimson morning while lowlands sleep in mist. Pioneering conscience keeps lonely bright watch until daylight spreads.",
    ),
    RawSabianEntry(
        "Chorus Of Varied Woodland Birds Conversing Across Oaks",
        "Vibrant Pluralism",
        "Orchestrating lively diverse perspectives into rich public choir",
        "Adding endless noisy chatter without listening closely",
        "Countless distinct calls weave sunlit canopy into playful layered conversation. Open-hearted vitality respects distinct melodies inside one shared forest.",
    ),
    RawSabianEntry(
        "Sea Mermaid Sitting Quietly Upon Moonlit Shoreline Rock",
        "Bridge Of Worlds",
        "Translating deep unconscious dreams smoothly into clear earthly speech",
        "Torn painfully between nostalgic depth and ordinary civic commitment",
        "Glistening tail meets cool salt tide as calm gaze watches bright silver breakers. Creative soul learns to weave deep myth straight onto firm land.",
    ),
    RawSabianEntry(
        "Sealed Letter Carried Swiftly Along Reliable Civic Post",
        "Trusted Resonance",
        "Validating heartfelt creative work cleanly across shared humanity",
        "Delaying necessary action out of false humility before peers",
        "Stamped paper opens cleanly beneath evening lamps carrying earned trust between distant minds. Authentic expression finds rightful welcome wherever honesty speaks.",
    ),
];

const VIRGO_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Portrait Painter Capturing Subtle Character Lines Honestly",
        "Fine Discernment",
        "Honoring revealing lived detail cleanly without shallow flattery",
        "Cruelly nitpicking blemishes while missing living soul",
        "Careful brushstrokes trace quiet wisdom etched around patient eyes and brows. Loving observation discerns enduring spirit straight through concrete facial geometry.",
    ),
    RawSabianEntry(
        "Crisp White Cross Towering Against Broad Alpine Horizon",
        "Clear Orientation",
        "Simplifying noisy complexity into clean upright ethical standard",
        "Condemning nuanced human struggles from icy moral peaks",
        "Stark geometric timber stands unmistakable against clean mountain winds. High integrity clears confusing fog and shows true north swiftly.",
    ),
    RawSabianEntry(
        "Twin Protectors Walking Quietly Beside Humble Threshold",
        "Quiet Shield",
        "Supporting fragile new beginnings gently with watchful care",
        "Imagining constant invisible rescue so practical diligence lapses",
        "Steadfast quiet presence guards ordinary corridors during unguarded seasons. Subtle protective clarity fosters calm courage amidst tangled logistics.",
    ),
    RawSabianEntry(
        "Children Sharing Merry Playground Games Without Prejudice",
        "Inclusive Fellowship",
        "Dissolving artificial hierarchies cleanly through unselfconscious play",
        "Minimizing real structural hurts with facile sentimentality",
        "Unforced laughter weaves distinct heritages effortlessly across sunlit sandboxes. Pure fairness honors every partner calmly by shared game and grace.",
    ),
    RawSabianEntry(
        "Focused Seer Observing Living Archetypes Inside Quiet Room",
        "Structured Intuition",
        "Organizing subtle intuitive impressions cleanly into disciplined craft",
        "Retreating defensively from real tasks into cryptic private visions",
        "Crisp inward sight separates vivid truth from chaotic fantasy smoothly. Sober method records subtle impressions so useful patterns stay accessible.",
    ),
    RawSabianEntry(
        "Brightly Lit Carousel Whirling With Painted Wooden Steeds",
        "Cyclic Delight",
        "Balancing diligent precision joyfully with light rhythmic motion",
        "Spinning busily in colorful circles without real progress",
        "Brass chimes and steady circular rotation translate mechanical gears into pure festive flight. Orderly cadence lets playful spirit soar calmly on smooth tracks.",
    ),
    RawSabianEntry(
        "Women Cloistered In Quiet Inner Courtyard Sharing Secrets",
        "Sacred Containment",
        "Protecting vulnerable growth quietly inside loyal sheltered circle",
        "Breeding stagnant rumor behind thick exclusionary walls",
        "Still sunlit fountains nurse delicate trust away from rough marketplace scrutiny. Wise containment preserves nuance until ideas mature safely.",
    ),
    RawSabianEntry(
        "Young Dancer Stepping Calmly Across Polished Rehearsal Floor",
        "Methodical Poise",
        "Treating humble daily exercises as gateways toward high artistry",
        "Stifling organic joy inside tense perfectionist fear of error",
        "Small balanced steps along sunlit mirrors refine clumsy vigor into effortless grace. Patient dedication builds magnificent confidence inch by quiet inch.",
    ),
    RawSabianEntry(
        "Master Futurist Painting Bold Canvas Across Radiant Studio",
        "Disciplined Vision",
        "Bridging exact technical draftsmanship seamlessly with daring scope",
        "Sprawling sloppy fragments across huge screens for empty shock",
        "Firm hand guides vibrant pigments cleanly into uncharted territory. True innovation pairs thorough apprenticeship with fearless imagination.",
    ),
    RawSabianEntry(
        "Twin Heads Gazing Steadily Beyond Shadowed Thresholds",
        "Bifocal Clarity",
        "Examining both outer mechanism and hidden purpose calmly",
        "Splitting thoughtful insight into cold critical ambivalence",
        "Calm balanced gaze refuses shallow one-eyed verdicts over complex matters. Paired intuition and logic see straight past tangled appearances.",
    ),
    RawSabianEntry(
        "Expectant Mother Holding Vivid Quiet Hope For Coming Child",
        "Patient Gestation",
        "Infusing routine preparation tenderly with noble quiet aspiration",
        "Burdensome perfectionism demanding specific outcomes from fresh life",
        "Tender imagination sketches highest integrity quietly into daily household craft. Dedicated care prepares sturdy welcome for emerging promise.",
    ),
    RawSabianEntry(
        "Bride Dropping Heavy Lace Veil As Clear Daylight Enters",
        "Candid Trust",
        "Revealing authentic self cleanly past formal protective ritual",
        "Tearing delicate sacred privacy apart out of cynical haste",
        "Ceremonial silk parts quietly so honest eyes meet without barrier. Clear candor transforms guarded tradition into living mutual kinship.",
    ),
    RawSabianEntry(
        "Steady Hands Calming High Strung Forces In Crisis",
        "Practical Mastery",
        "Applying crisp calm triage precisely where tension peaks",
        "Trying rigidly to dictate chaos instead of listening deeply",
        "Calm competent hands steady frantic motion right at focal turning points. Focused preparation shines brightly whenever panic rattles louder voices.",
    ),
    RawSabianEntry(
        "Archivist Illuminating Century-Old Parchment Coat Of Arms",
        "Rooted Continuity",
        "Honoring noble ancestral craft inside present humble service",
        "Polishing dusty genealogy obsessively to excuse current inertia",
        "Fine brushwork restores fading parchment cleanly so living memory endures. Deep respect for hard-won lineage steadies courageous modern work.",
    ),
    RawSabianEntry(
        "Lace Handkerchief Folded With Neat Classic Precision",
        "Quiet Refinement",
        "Carrying disciplined poise gracefully through small daily habits",
        "Mistaking spotless manners for deep moral courage",
        "Crisp cotton stitches record generations of patient careful needlework inside tiny squares. Unassuming cleanliness dignifies ordinary moments quietly.",
    ),
    RawSabianEntry(
        "Playful Orangutan Mimicking Trainer In Bright Zoo Ring",
        "Humorous Insight",
        "Recognizing raw instinct inside polished rational habits kindly",
        "Escaping earnest growth into clumsy mimicking farce",
        "Agile mimicry mirrors serious scholars humorously under bright summer skies. Cheerful humility keeps meticulous intellect warm, grounded, and adaptable.",
    ),
    RawSabianEntry(
        "Dormant Volcano Exhaling Pale Steam Over Lush Vineyards",
        "Deep Release",
        "Addressing slow subterranean pressure cleanly before fracture hits",
        "Suppressing simmering discontent under rigid neat polite calm",
        "Patient geologic warmth reminds neat tilled slopes of vast living depth beneath. Timely honesty channels fierce passion safely into fertile richness.",
    ),
    RawSabianEntry(
        "Seance Medium Reading Subterranean Symbols On Ouija Board",
        "Uncensored Listening",
        "Translating subtle overlooked currents thoughtfully into plain testing",
        "Letting vague suggestion dictate daily rational choices",
        "Fine wooden pointer glides lightly across carved letters wherever tension softens. Receptive focus catches subtle hints that noisy logic misses.",
    ),
    RawSabianEntry(
        "Swimmers Churning Clear Cold River Along Marked Lanes",
        "Clean Competition",
        "Testing disciplined stamina cleanly inside shared fair currents",
        "Treating collaborative rivers purely as cutthroat sprint lanes",
        "Crisp strokes slice cool rapids forward in exhilarating coordinated pace. Measured effort turns brisk resistance into healthy invigorating strength.",
    ),
    RawSabianEntry(
        "Covered Caravan Rolling Across Open Prairie Toward Horizon",
        "Collective Venture",
        "Sustaining tedious miles smoothly through steady cooperative order",
        "Trapping brave exploration inside rigid petty caravan bureaucracy",
        "Packed timber wheels creak calmly westward under patient team discipline. Clear division of chores lets bold frontiers stay hospitable and sane.",
    ),
    RawSabianEntry(
        "Focused Girls' Basketball Squad Passing Swiftly Up Court",
        "Agile Synergy",
        "Coordinating brisk individual roles smoothly inside common strategy",
        "Confusing frantic busy activity with effective teamwork",
        "Sharp crisp passes cut cleanly down sunlit hardwood without wasted dribble. True efficiency marries disciplined drill with fluid mutual awareness.",
    ),
    RawSabianEntry(
        "Ornate Royal Seal Embossed Cleanly Upon Cream Charter",
        "Authorized Trust",
        "Committing personal signature faithfully to verified merit",
        "Borrowing hollow institutional prestige to mask thin substance",
        "Weighted brass impresses clear ancient emblem across fresh crisp ink. Earned authority guarantees quality transparently before broad communities.",
    ),
    RawSabianEntry(
        "Skilled Animal Trainer Stepping Into Bright Ring With Lions",
        "Focused Equilibrium",
        "Harmonizing fierce raw power through calm unyielding attention",
        "Controlling vital instincts rigidly through brittle anxious whips",
        "Steady gaze and calm voice tame roaring vitality cleanly under circus domes. Quiet fearlessness transforms potential chaos into mutual dignified focus.",
    ),
    RawSabianEntry(
        "Shepherdess Guiding Calm Lamb Over Cool Dawn Grass",
        "Gentle Care",
        "Balancing humble gentle presence cleanly alongside patient vigor",
        "Clinging softly to naive innocence to dodge sturdy responsibility",
        "Bright white coat steps softly alongside quiet child hooves past sparkling clover. Unforced kindness holds natural sway past loud coercive noise.",
    ),
    RawSabianEntry(
        "Banner Hung At Half-Mast Framing Quiet Civic Courtyard",
        "Earned Closure",
        "Honoring completed public service with clean dignified silence",
        "Wallowing long-term in solemn performance after mourning ends",
        "Measured cloth floats gently beneath crisp afternoon skies in collective respect. Dignified endings close chapters cleanly so fresh duty steps forward.",
    ),
    RawSabianEntry(
        "Fumigating Incense Burner Sweeping Sanctuary Rows Cleanly",
        "Sacred Purification",
        "Clearing accumulated mental noise systematically for quiet clarity",
        "Obsessing endlessly over tiny flaws while withholding open love",
        "Fragrant wisps curl gracefully down quiet aisles to prepare crisp focus. Ritual order resets weary attention cleanly for authentic presence.",
    ),
    RawSabianEntry(
        "Dignified Tea Circle Hosting Quiet Gracious Afternoon",
        "Cultivated Poise",
        "Nurturing subtle mutual regard inside unhurried civil warmth",
        "Turning refined social ritual into cold snobbish gossip club",
        "Porcelain cups clink gently across white linen while measured wit softens fatigue. Courteous restraint protects subtle conversation from coarse noise.",
    ),
    RawSabianEntry(
        "Bald Orator Claiming Commanding Presence Without Ornament",
        "Unadorned Authority",
        "Relying strictly on stripped-down truth and direct vitality",
        "Forcing uncompromising abruptness when diplomacy heals cleanly",
        "Plain skull reflects crisp studio lamps while forceful presence drops weak excuses. Essential truth needs no ornate costume to move open minds.",
    ),
    RawSabianEntry(
        "Seeker Studying Deep Esoteric Glyphs Across Weathered Scroll",
        "Silent Decoding",
        "Distilling concrete lived lessons out of dense timeless patterns",
        "Collecting arcane keys strictly for solitary intellectual superiority",
        "Long study yields crisp recognition straight across silent ancient margins. Methodical patience bridges tangible experience seamlessly with quiet wisdom.",
    ),
    RawSabianEntry(
        "Scout Ignoring Passing Distractions To Finish Urgent Duty",
        "Pure Concentration",
        "Honoring pressing essential responsibility without false flourish",
        "Tuning out vital humane signals beneath narrow tunnel vision",
        "Steady eyes stay riveted along crisp compass needles right up to the final step. Self-forgetful diligence completes clean service quietly on schedule.",
    ),
];

const LIBRA_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Pinned Swallowtail Butterfly Gleaming Inside Museum Glass",
        "Perfected Form",
        "Preserving fleeting insights clearly inside luminous timeless geometry",
        "Pinning living affection dead under sterile analytical critique",
        "Iridescent wings stand suspended symmetrically as shared collective emblem of achieved balance. Beauty asks eternal appreciation without snuffing spontaneous flight elsewhere.",
    ),
    RawSabianEntry(
        "Lantern-Lit Torch Of Accumulated Ages Passing Into Dawn",
        "Living Continuity",
        "Weaving timeless ancestral breakthroughs forward into fresh present choices",
        "Mistaking nostalgic preservation for creative cultural renewal",
        "Generations carry luminous flame smoothly across midnight transitions into brighter light. Wisdom stays alive when every recipient applies it directly to daily fairness.",
    ),
    RawSabianEntry(
        "Crisp New Day Transforming Sleeping Meadows With Quiet Grace",
        "Fresh Synthesis",
        "Stepping cleanly past lingering past tension into balanced clarity",
        "Assuming morning harmony spares honest daily reckoning",
        "Gentle amber sunrise bathes misted furrows after long sorting seasons. Quiet renewal confirms balanced reciprocity clears old heaviness naturally.",
    ),
    RawSabianEntry(
        "Companions Clustered Warmly Round Crackling Wilderness Campfire",
        "Shared Warmth",
        "Gathering disparate talents warmly around open mutual hearth",
        "Merging softly into group consensus to evade solo commitment",
        "Glowing sparks lift softly through dark pines as honest stories join distinct lives cleanly. Companionship builds sanctuary right inside wild uncharted woods.",
    ),
    RawSabianEntry(
        "Patient Teacher Sharing Core Wisdom Beside Hearth With Seekers",
        "Distilled Lineage",
        "Transmitting living essentials plainly to students genuinely ready",
        "Hoarding authoritative insight behind elitist private initiation fees",
        "True mentor measures readiness cleanly rather than broadcasting pearls casually. Open hearts sitting quietly beside clear flame receive durable orientation.",
    ),
    RawSabianEntry(
        "Young Idealist Watching Radiant Dreams Take Concrete Outlines",
        "Visionary Alignment",
        "Translating earnest private ideals carefully into shared public design",
        "Mistaking vivid daydream wish-lists for committed collaborative construction",
        "Evening glow paints subtle forms inside hopeful consciousness seeking durable form. Creative patience tests abstract beauty cleanly against material gravity.",
    ),
    RawSabianEntry(
        "Calm Guardian Tending Delicate Flocks Across Garden Pond",
        "Vigilant Tenderness",
        "Guarding emerging sensitive connections patiently against clumsy disruption",
        "Hovering anxiously over autonomous partners under guise of service",
        "Bare feet pause gently beside reed banks where delicate lives feed undisturbed. Quiet attention fosters safety cleanly without intrusive control.",
    ),
    RawSabianEntry(
        "Hearth Flame Blazing Brightly Inside Quietly Abandoned Cottage",
        "Silent Fidelity",
        "Keeping living welcome warm steadily despite temporary outward solitude",
        "Fanning sterile nostalgia inside rooms long emptied of genuine ties",
        "Resilient embers glow patiently across cold floors awaiting returning footsteps cleanly. Authentic presence honors inner light regardless of sparse applause.",
    ),
    RawSabianEntry(
        "Old Masters Hanging Side By Side Along Museum Gallery Walls",
        "Enduring Resonance",
        "Curating lasting human excellence smoothly beyond passing trend cycles",
        "Measuring living contemporary risks exclusively against gilded dead echoes",
        "Quiet oak halls hold centuries of luminous effort in calm dialogue across stillness. Exposure to timeless proportion steadies modern creative judgment.",
    ),
    RawSabianEntry(
        "Weather-Worn Canoe Drawn Safely Across Quiet Shoals At Dusk",
        "Earned Safe Harbor",
        "Guiding tempest-tested ties serenely past treacherous rushing rapids",
        "Beaching permanently out of timidity after modest rough currents",
        "Scarred cedar hull rests squarely upon smooth pebbles beneath calm sky. Hard-won seamanship knows exact cadence when courage meets quiet shores.",
    ),
    RawSabianEntry(
        "Wise Mentor Adjusting Spectacles Beside Bright Chattering Classroom",
        "Patient Pedagogy",
        "Meeting boisterous youthful confusion cleanly with amused steady clarity",
        "Looking sternly down through dusty rims while disconnecting from wonder",
        "Kind crinkling eyes smile patiently over restless desks remembering youthful fire. Seasoned clarity welcomes imperfect curiosity cheerfully onward.",
    ),
    RawSabianEntry(
        "Weary Coal Miners Rising Quietly Out Of Deep Underground Lift",
        "Common Release",
        "Rejoining bright open daylight together after heavy shared labor",
        "Staying grimly defined by subterranean scars long past shift bells",
        "Soot-streaked helmets squint cheerfully together beneath clean blue clouds. Honest shared exhaustion earns equal dignity under open sun.",
    ),
    RawSabianEntry(
        "Soap Bubbles Floating Lightly Above Focused Playful Children",
        "Buoyant Grace",
        "Finding iridescent wonder effortlessly inside transient airy experiments",
        "Chasing fragile shimmering mirages instead of laying sturdy foundations",
        "Sunlight spins spinning spheres across front lawns proving grace weighs almost nothing. Light spirit keeps serious engineering from turning grey and grim.",
    ),
    RawSabianEntry(
        "Siesta Shade Cooling Sunlit Courtyard During Intense Noon Heat",
        "Smart Pacing",
        "Stepping cleanly aside from peak friction to conserve wise stamina",
        "Sleeping lazily straight through urgent civic duty past twilight",
        "Heavy noon heat invites balanced retreat beneath whitewashed courtyard arches. Wise rhythm respects recovery just as deeply as brisk industry.",
    ),
    RawSabianEntry(
        "Spinning Circular Patterns Repeating Calmly Along Smooth Path",
        "Harmonic Rhythm",
        "Balancing opposing drives effortlessly along steady orbital cycles",
        "Spinning lazily inside cozy routines to dodge novel frontiers",
        "Balanced curves trace symmetrical motion cleanly around calm steady centers. Repose inside dependable rhythm conserves strength for subtle mastery.",
    ),
    RawSabianEntry(
        "Torn Jetty Timber Scattered Calmly After Autumn Storm",
        "Adaptive Reset",
        "Clearing damaged structures straightforwardly so sound bridges rebuild",
        "Mourning cracked posts bitterly instead of learning stronger engineering",
        "After fierce coastal fury recedes, splintered planks point cleanly toward better piling design. Honest salvage starts balanced rebuilding right upon firm bedrock.",
    ),
    RawSabianEntry(
        "Veteran Navigator Reading Quiet Waters From Stern Deck",
        "Seasoned Foresight",
        "Steering steady community courses smoothly around submerged snags",
        "Nursing cynical suspicion toward every serene sky out of old trauma",
        "Practiced eyes weigh ripple shapes and shifting channel buoys without anxious panic. Quiet experience notices currents well before hulls graze sand.",
    ),
    RawSabianEntry(
        "Arrested Companions Linked Briefly Under Watchful Custody",
        "Mutual Accountability",
        "Accepting fair shared consequences cleanly alongside genuine repair",
        "Blaming partners loudly to wriggle loose from equal civic duty",
        "Misjudged impulses meet impartial public boundary demanding honest reckoning cleanly. Clean accountability opens direct passage back into restored trust.",
    ),
    RawSabianEntry(
        "Masked Outlaws Sheltered Briefly Behind Dark Roadside Brush",
        "Hidden Contrast",
        "Recognizing unintegrated dissent lurking silently past polite conventions",
        "Romanticizing rebellious transgression purely for dark rebellious edge",
        "Subversive pressure gathers quietly along society's unlit edges whenever fairness lapses. Honest awareness transforms rebellion from blind raid into reform.",
    ),
    RawSabianEntry(
        "Cantor Singing Clear Ancient Liturgy Beneath Quiet Stone Vault",
        "Steadfast Devotion",
        "Honoring timeless moral anchors faithfully across turbulent generations",
        "Confusing inflexible formal orthodoxy with living compassionate grace",
        "Measured voice climbs smoothly toward quiet timber ceilings gathering scattered hearts cleanly. Steadfast continuity steadies shared values across dizzy social turns.",
    ),
    RawSabianEntry(
        "Holiday Crowds Thronging Bright Sunlit Seaside Sand",
        "Egalitarian Warmth",
        "Enjoying common ordinary leisure openly alongside fellow citizens",
        "Drowning delicate private sensitivity inside heedless mass clamor",
        "Salt spray wets bustling boardwalk crowds laughing freely beneath broad striped umbrellas. Simple common pleasure levels harsh social ranks gently into equality.",
    ),
    RawSabianEntry(
        "Young Companion Tossing Fresh Crumb Seeds To Park Birds",
        "Unforced Kindness",
        "Disarming restless anxiety effortlessly through small warm care",
        "Offering effortless hollow distraction instead of steady reliable commitment",
        "Quiet outstretched palm draws bright wings comfortably right beside busy benches. Gentle trust blooms swiftly wherever threat vanishes openly.",
    ),
    RawSabianEntry(
        "Rooster Greeting Dawn Clear Above Frost-Rim Fence Post",
        "Alert Herald",
        "Sounding decisive honest alarm cleanly when passive drift grows stale",
        "Shouting vain territorial noise daily past welcome listening ears",
        "Crisp golden comb lifts proudly above chilled barn roofs splitting pale quiet sky. Clear bold awareness summons sleepy partners toward fresh daylight cleanly.",
    ),
    RawSabianEntry(
        "Extra Vivid Wing Balanced Gracefully Upon Monarch Flight",
        "Emergent Nuance",
        "Honoring unexpected intuitive leaps completing plain logic smoothly",
        "Chasing rare eccentric quirks while neglecting common solid footing",
        "Subtle organic deviation grants brighter poise over broad open meadow breezes. Delicate unexpected symmetry transforms routine patterns cleanly.",
    ),
    RawSabianEntry(
        "Golden Autumn Foliage Whispering Gentle Change Along Avenue",
        "Graceful Transition",
        "Releasing completed seasons gently into luminous gratitude and peace",
        "Clinging frantically onto faded roles after fruit has cleanly dropped",
        "Burnished amber leaves drift peacefully down quiet paved paths without fear. Harmonious poise turns inevitable passage into luminous richness.",
    ),
    RawSabianEntry(
        "Golden Eagle And Pure White Dove Passing Calmly Mid-Sky",
        "Power And Peace",
        "Marrying bold executive vision cleanly with gentle conciliatory warmth",
        "Oscillating erratically between fierce aggression and weak appeasement",
        "Mighty talons and tender swift wings balance wide open air cleanly together. True equilibrium weaves fierce willpower and healing grace simultaneously.",
    ),
    RawSabianEntry(
        "Small Biplane Banking Cleanly Above Gathering Cloud Horizon",
        "Elevated Perspective",
        "Lifting cramped tangled disputes into lucid big-picture proportion",
        "Detaching coolly above ordinary ground obligations inside ivory clouds",
        "Sturdy wings climb steadily past heavy town fog into brilliant crisp noon sun. Distance reveals clear connecting roads invisible inside dense valleys.",
    ),
    RawSabianEntry(
        "Lone Stranger Walking Quietly Through Unfamiliar Radiant Dawn",
        "Independent Conscience",
        "Accepting quiet solitude cleanly while integrity realigns clear ground",
        "Withdrawing stubbornly into resentful exile away from honest peers",
        "Rising morning mists clear gradually around unhurried footsteps seeking genuine truth. Brief noble solitude sharpens clarity cleanly before fresh bonds form.",
    ),
    RawSabianEntry(
        "Humanity Striving Steadily To Bridge Separate Inner Realms",
        "Synthesizing Will",
        "Weaving analytical intellect patiently into deep living empathy",
        "Forcing tidy intellectual formulas over messy spiritual paradox",
        "Patient inquiry joins visible measurement silently alongside invisible sacred depth. Persistent curiosity lifts separated kingdoms smoothly into mutual grace.",
    ),
    RawSabianEntry(
        "Three Ponderous Crags Anchoring Wide Mountain Summit Wisdom",
        "Accumulated Insight",
        "Distilling complex life experience serenely into calm lucid counsel",
        "Playing solemn infallible oracle over vibrant young explorers",
        "Weathered granite peaks rest evenly above quiet timberline cradling silent sky. Ripened balance integrates body, mind, and spirit peacefully as one.",
    ),
];

const SCORPIO_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Packed City Bus Rolling Briskly Along Busy Avenue",
        "Shared Destiny",
        "Stepping squarely into deep collective currents alongside real peers",
        "Hiding private anxieties silently behind crowded casual chatter",
        "Individual boundaries thin quickly as commuters share tight space toward common crossroads. Intensity deepens immediately when heart enters unvarnished public stakes.",
    ),
    RawSabianEntry(
        "Shattered Perfume Vial Releasing Lingering Rose Essence",
        "Transformative Release",
        "Harvesting enduring richness cleanly after fragile old shells break",
        "Clinging desperately to empty cracked containers long past scent",
        "Fragile glass gives way suddenly, filling quiet rooms with unforgettable poignant fragrance. Deep transformation reveals essential spirit once guarded boundaries drop.",
    ),
    RawSabianEntry(
        "Neighbors Raising Timber Barn Frame Together At Sunup",
        "Mutual Foundation",
        "Pooling concentrated muscle silently into durable community sanctuary",
        "Expecting instant rescue cleanly without lending sturdy steady hands",
        "Heavy beams lift smoothly into notched mortises as shared sweat seals quiet loyalty. Deep solidarity turns staggering private weight into crisp solid walls.",
    ),
    RawSabianEntry(
        "Youthful Candle Flame Guarded Carefully Inside Altar Glass",
        "Quiet Devotion",
        "Protecting tender earnest aspiration patiently inside deep shared reverence",
        "Extinguishing bold personal initiative under anxious conformist piety",
        "Small steady beeswax flame shines softly against towering marble vaults without trembling. Sincere focus connects modest human breath calmly toward infinite mystery.",
    ),
    RawSabianEntry(
        "Massive Coastal Cliff Defying Relentless Crashing Tides",
        "Unshaken Core",
        "Anchoring core integrity deeply beneath stormy emotional surf",
        "Hardening defensive bitterness indefinitely against honest human warmth",
        "Granite shoulders meet boiling white surf cleanly through timeless nights without retreat. Steady endurance weathers violent crises calmly by remaining true.",
    ),
    RawSabianEntry(
        "Weathered Prospector Panning Mountain Silt For Pure Gold",
        "Relentless Depth",
        "Washing away noisy dross patiently to uncover solid enduring ore",
        "Obsessing feverishly over secret caches while starving living bonds",
        "Cold icy currents numb gritty fingers until bright heavy grains glint cleanly at rim. Deep penetration refuses superficial surface noise until true worth gleams.",
    ),
    RawSabianEntry(
        "Deep-Sea Diver Probing Dark Quiet Trench Floors Carefully",
        "Abyssal Inquiry",
        "Descending steadily into hidden psychic roots with disciplined gear",
        "Diving recklessly inside raw trauma unprepared for rising pressure",
        "Heavy brass helmet illuminates silent sunken reefs untouched by surface wave gossip. Courageous scrutiny discovers strange quiet treasures beneath stormy tides.",
    ),
    RawSabianEntry(
        "Full Moon Bathing Calm Midnight Mountain Lake In Silver",
        "Reflective Grace",
        "Receiving quiet intuitive depth calmly once frantic waves still",
        "Escaping gritty daylight decisions inside passive enchanted reverie",
        "Cold silver light rests serenely across smooth dark alpine basins far from town noise. Deep emotional clarity mirrors boundless sky whenever vanity falls silent.",
    ),
    RawSabianEntry(
        "Dentist Repairing Tender Hidden Cavity With Focused Precision",
        "Skilled Remediation",
        "Facing awkward sharp decay directly with steady clean craft",
        "Poking mercilessly at minor human flaws out of cold cruelty",
        "Steady bright lamp exposes tiny fractures neatly before quiet ruin spreads deeper. Honest healing welcomes surgical clarity straight past timid avoidance.",
    ),
    RawSabianEntry(
        "Warm Veterans Sharing Quiet Meal Beneath Familiar Roof",
        "Tempered Brotherhood",
        "Honoring deep forged bonds cleanly across calm ordinary tables",
        "Defining present loyalty purely through shared old wounds",
        "Hard-tested companions pass honest bread serenely without dramatic boast or tear. Shared endurance ripens smoothly into quiet unbreakable affection.",
    ),
    RawSabianEntry(
        "Rescue Crew Plucking Stranded Swimmer Cleanly From Surf",
        "Urgent Compassion",
        "Stepping boldly across cold danger whenever genuine distress calls",
        "Inserting dramatic heroic rescue into quiet lives seeking simple breath",
        "Strong linked arms break foaming surf line swiftly to haul weary life shoreward. Authentic love moves fast beyond timid comfort toward real aid.",
    ),
    RawSabianEntry(
        "Lavish State Banquet Unfolding Under Crystal Chandeliers",
        "Refined Power",
        "Channeling subtle social stature calmly toward constructive public alliance",
        "Trading honest moral conviction neatly inside velvet intrigue",
        "Glinting silver and soft candlelight frame subtle diplomatic exchanges beneath high arches. Focused restraint masters complex collective spaces cleanly without bluster.",
    ),
    RawSabianEntry(
        "Inventor Testing Bold New Engine Parts Across Cluttered Bench",
        "Resourceful Alchemist",
        "Synthesizing stubborn discordant facts quietly into working breakthroughs",
        "Isolating fiercely inside obsessive tinkerers' caves beyond shared life",
        "Copper coils, smudged blueprints, and stubborn patience unite scattered theories cleanly into torque. Real transformation tests daring hunches practically against live iron.",
    ),
    RawSabianEntry(
        "Linesmen Stringing High Voltage Cables Across Steep Ridges",
        "Vital Linkage",
        "Establishing rugged essential power bridges past rough terrain",
        "Bypassing sensitive community nuance simply for raw speed and scale",
        "Climbing spurs bite crisp pine bark while gleaming cables knit remote cabins smoothly into grid. Bold service restores glowing current through darkest mountain miles.",
    ),
    RawSabianEntry(
        "Playful Youth Climbing Sun-Warmed Sand Dunes Near Dusk",
        "Unburdened Vitality",
        "Meeting steep loose challenges joyfully with agile honest vigor",
        "Ignoring shifting unstable ground while chasing loud thrills blindly",
        "Laughing barefoot steps rise cheerfully above crumbling golden ridges toward crisp sea wind. Healthy resilience greets shifting slopes playfully rather than grim dread.",
    ),
    RawSabianEntry(
        "Shy Maiden Breaking Suddenly Into Radiant Warm Smile",
        "Candid Blossom",
        "Letting quiet guarded tenderness shine honestly across cautious distance",
        "Flashing disarming warmth tactically to sway hesitant allies",
        "Controlled reserve melts swiftly around gentle eyes warming chilly rooms immediately. Genuine openness disarms guarded tension far quicker than clever strategy.",
    ),
    RawSabianEntry(
        "Pregnant Woman Guarding Quiet Solitude In Soft Lamp Glow",
        "Sacred Gestation",
        "Trusting quiet inner fertility patiently past restless social chatter",
        "Sealing living affection coldly behind fearful protective glass",
        "Warm tranquil pulse listens calmly inward while hidden potential gathers durable strength. Deep transformation takes clean shape quietly away from impatient interference.",
    ),
    RawSabianEntry(
        "Brisk Wind Carving Crisp Autumn Colors Through Open Timber",
        "Vibrant Maturity",
        "Expressing deep passion clearly as ripe seasonal transformation",
        "Burning through shared reserves recklessly in flashy late spectacle",
        "Crimson maple canopies blaze calmly beneath crisp azure light announcing rich change. Deep feeling achieves radiant clarity cleanly once youthful turbulence ripens.",
    ),
    RawSabianEntry(
        "Bright Parrot Echoing Snatches Of Conversing Crewmen",
        "Channeling Voice",
        "Picking up subtle environmental truth accurately past literal script",
        "Repeating borrowed cynicism loudly without checking truth inside",
        "Sharp attentive mimicry absorbs hidden moods cleanly down cramped cabin quarters. Alert awareness distinguishes living original speech from noisy habitual echo.",
    ),
    RawSabianEntry(
        "Strong Hand Sweeping Heavy Velvet Curtains Aside Smoothly",
        "Fearless Exposure",
        "Illuminating hidden thresholds courageously when readiness matures",
        "Tearing fragile secrets roughly apart simply to prove sharp strength",
        "Heavy crimson cloth parts swiftly revealing luminous uncharted space right behind shadow. Honest penetration greets mystery calmly without superstitious fear.",
    ),
    RawSabianEntry(
        "Brave Soldier Standing Firm On Duty Against Petty Pressure",
        "Principled Defiance",
        "Honoring higher ethical conscience steadily despite noisy intimidation",
        "Picking rigid confrontational fights merely to showcase rebel pride",
        "Quiet backbone resists unjust orders smoothly without noisy theatrics or panic. Clean fidelity draws its calm strength from deeply anchored inner honor.",
    ),
    RawSabianEntry(
        "Sportsmen Trailing Fast Game Carefully Over Autumn Marsh",
        "Focused Drive",
        "Channeling intense instinctive energy respectfully inside clean ethics",
        "Pressing relentless ruthless pursuit purely to claim bitter conquest",
        "Boots sink carefully past frosty cattails while keen alertness tracks faint windward movement. Deep passion excels once fierce drive submits cleanly to natural rhythm.",
    ),
    RawSabianEntry(
        "White Rabbit Stepping Boldly Through Magic Stage Transformation",
        "Pure Transmutation",
        "Welcoming unexpected subtle miracles cheerfully inside plain clay reality",
        "Waiting naively on theatrical tricks instead of steady transformative work",
        "Gentle creature appears calmly above velvet top hats reminding logic of playful mystery. Creative faith converts dense obstacle smoothly into surprising grace.",
    ),
    RawSabianEntry(
        "Hushed Pilgrims Descending Winding Path Past Sacred Shrine",
        "Applied Insight",
        "Translating peak mystical experience gently down into honest neighborhood service",
        "Clinging selfishly onto rare spiritual highs to evade common streets",
        "Shining calm faces bring quiet serene grace back down steep stony trails toward markets. True depth proves authentic only once it softens everyday kindness.",
    ),
    RawSabianEntry(
        "Diagnostic X-Ray Revealing Clean Structural Bone Truth",
        "Penetrating Clarity",
        "Seeing directly through surface charm toward core honest frame",
        "Wielding cold surgical scrutiny harshly over tender vulnerable ties",
        "Calm gray shadows trace crisp hidden architecture right underneath soft surface tissue. Clear depth refuses comforting illusions while seeking honest sturdy healing.",
    ),
    RawSabianEntry(
        "Swift Tribesmen Pitching Bright Camp Inside Quiet Valley",
        "Agile Mastery",
        "Settling flexibly inside changing landscapes without clumsy heavy baggage",
        "Pulling stakes restlessly at every hard relational demand",
        "Sturdy poles rise smoothly across warm prairie dust before evening stars brighten cleanly. Resourceful focus makes temporary ground genuinely hospitable and bold.",
    ),
    RawSabianEntry(
        "Thundering Marching Band Filling Quiet Village Boulevard",
        "Triumphant Pulse",
        "Marshaling deep emotional intensity gracefully into unified uplifting sound",
        "Bullying gentle dissent beneath loud triumphant parade drums",
        "Brass bells gleam crisply in synchronized rows turning collective effort into resonant cadence. Shared courage celebrates hard-won persistence openly under sunny skies.",
    ),
    RawSabianEntry(
        "Wise Legend Keeper Welcoming New Arrivals Beneath Night Sky",
        "Stewarded Welcome",
        "Guiding initiates patiently into shared stewardship across quiet borders",
        "Exercising aloof patronizing judgment beneath hollow ceremonial smiles",
        "Gentle nod and clear gaze invite eager strangers steadily round calm council warmth. Seasoned depth converts mystery from territory wall into shared shelter.",
    ),
    RawSabianEntry(
        "Weary Companion Pleading Tearfully Before Calm Magistrate",
        "Merciful Justice",
        "Balancing stern honest law smoothly with humane empathetic discernment",
        "Using emotional theatricality cleverly to sidestep real accountability",
        "Quiet bench weighs broken rules alongside battered sincere humanity honestly without scorn. Deep maturity weaves rigorous accountability tightly around tender mercy.",
    ),
    RawSabianEntry(
        "Trickster Children Laughing Down Leafy Lantern Streets",
        "Clean Catharsis",
        "Venting dark heavy solemnity playfully through harmless seasonal release",
        "Indulging petty destructive mischief cloaked neatly inside playful costumes",
        "Paper masks and warm porch lamps playfully dissolve grim winter fear across twilight lawns. Lighthearted release empties hidden dread cleanly before winter deepens.",
    ),
];

const SAGITTARIUS_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Seasoned Veterans Gathering Warmly Inside Local Civic Hall",
        "Comradely Purpose",
        "Uniting hard-tested citizens joyfully around open civic ideals",
        "Glorifying rigid warlike nostalgia long after peace arrives",
        "Warm handshakes reunite weathered companions across oak benches sharing clear stories calmly. Shared conviction widens personal intensity cleanly into joyful brotherhood.",
    ),
    RawSabianEntry(
        "Crisp Foam Cresting Deep Green Atlantic Breakers Under Wind",
        "Rhythmic Vigor",
        "Surfing surging universal impulses gracefully without shallow panic",
        "Getting tossed recklessly overboard by grand swelling restlessness",
        "Vast rhythmic wind drives white spray smoothly across endless shimmering ocean trenches cleanly. Vibrant faith leaps naturally wherever wide open horizons breathe.",
    ),
    RawSabianEntry(
        "Focused Players Studying Patient Moves On Carved Ivory Chessboard",
        "Strategic Scope",
        "Honoring calm long-term foresight seamlessly amidst bold adventure",
        "Overthinking endless theoretical moves until spontaneous joy freezes",
        "Disciplined intelligence traces ten clear consequences patiently across silent wood squares. Strategic poise converts enthusiastic dash into durable philosophical craft.",
    ),
    RawSabianEntry(
        "Young Child Taking Steady Balanced Steps Alongside Guiding Arms",
        "Joyful Trust",
        "Stepping bravely onto unfamiliar wide floors with cheerful confidence",
        "Rushing headlong past needed guidance out of reckless pride",
        "Bright eyes lock ahead across sunlit rugs while careful fingers step cleanly unassisted. Courage grows sweetly whenever sturdy love applauds honest attempts.",
    ),
    RawSabianEntry(
        "Watchful Owl Perched Motionless Above Dark Pine Canopy",
        "Silent Vigilance",
        "Perceiving large nocturnal patterns clearly without frantic chatter",
        "Hiding aloft inside haughty solitary judgment above ordinary struggles",
        "Amber eyes scan shadowed valleys cleanly through total dark hush without wasted motion. Quiet contemplation discerns deeper wisdom cleanly past loud daytime rumors.",
    ),
    RawSabianEntry(
        "Balanced Teams Playing Fair Clean Matches On Green Turf",
        "Sporting Honor",
        "Celebrating vigorous competitive drive warmly under transparent shared rules",
        "Elevating tribal partisan rivalry well past cheerful honest play",
        "Sharp clean volleys streak evenly across crisp chalk lines beneath sunny banners. Fair sport channels fierce partisan fire smoothly into genuine mutual respect.",
    ),
    RawSabianEntry(
        "Mischievous Eros Tapping Softly Against Heavy Shut Windows",
        "Waking Affection",
        "Welcoming spontaneous warm vitality playfully into stiff dignified lives",
        "Resisting vulnerable delight strictly inside dry guarded doctrines",
        "Warm playful wings rustle outside serious oak studies asking fresh tender entrance. Joyous openness reminds stern wisdom why human affection burns bright.",
    ),
    RawSabianEntry(
        "Molten Ore Forging Deep Quiet Strata Underneath Mountains",
        "Incubated Conviction",
        "Letting fierce core ideals temper quietly inside durable quiet bedrock",
        "Sitting coldly passive behind thick layers long after forming cools",
        "Vast silent pressure crystallizes luminous mineral veins smoothly inside dark subterranean stone. Patient inward gestation prepares unshakable timeless conviction.",
    ),
    RawSabianEntry(
        "Kind Caretaker Guiding Hesitant Steps Up Timber Porch Stairs",
        "Encouraging Grace",
        "Lifting emerging courage patiently up unfamiliar thresholds step by step",
        "Doing steep climb clumsily for loved ones instead of cheering plainly",
        "Steady warm palm stays lightly underneath tentative stride along sunlit treads cleanly. Gentle encouragement empowers confident self-reliance naturally over time.",
    ),
    RawSabianEntry(
        "Theatrical Actor Stealing Spotlight With Vivid Golden Crown",
        "Archetypal Drama",
        "Dramatizing universal timeless principles vividly to wake sleeping crowds",
        "Mistaking flashy grand applause cleanly for living personal integrity",
        "Sweeping velvet cape commands entire darkened halls with resonant clear diction. Noble performance lifts daily struggle briefly into heroic vivid proportion.",
    ),
    RawSabianEntry(
        "Low Oil Lamp Shining Steadily Before Carved Bodhisattva",
        "Contemplative Flame",
        "Cultivating lucid inward stillness quietly beneath grand worldly adventures",
        "Escaping pressing relational duty inside passive quiet incense fog",
        "Steady quiet flame dances calmly against ancient stone smile inside quiet sanctuary shadows. Wisdom illuminates dark questions softly from quiet unhurried presence.",
    ),
    RawSabianEntry(
        "Flag Shifting Calmly Into Golden Signet Wing Above Spire",
        "Evolving Ideal",
        "Maturing rigid early patriotism smoothly into universal soaring clarity",
        "Chasing flashy shifting banners purely to avoid honest grounded loyalty",
        "Weathered cloth catches clear noon sun while timeless emblematic silhouette takes crisp bright flight. Living ideals constantly refine parochial emblems toward clear universal truth.",
    ),
    RawSabianEntry(
        "Windowed Past Clearing Gently Into Radiant Fresh Morning",
        "Clean Redemption",
        "Accepting quiet sorrow sincerely until luminous new purpose rises",
        "Drowning present vibrant possibilities beneath pious perpetual widow weeds",
        "Soft clean daylight warms drawn linen quietly after heavy sorrow completes its cycle cleanly. Resilient hope turns closed chapters gently into calm new service.",
    ),
    RawSabianEntry(
        "Weathered Pyramids And Sphinx Guarding Silent Desert Horizons",
        "Ancestral Architecture",
        "Drawing calm steadiness confidently from timeless universal laws",
        "Using grand archaic monumentality to belittle fragile living growth",
        "Precise limestone geometry cuts crisp lines against blazing cobalt noon sky effortlessly. True wisdom remembers cosmic proportion cleanly outlasts passing noisy empires.",
    ),
    RawSabianEntry(
        "Crisp Groundhog Peeking Calmly Out Across February Snow",
        "Seasonal Timing",
        "Reading concrete environmental signs quietly before launching bold journeys",
        "Hiding cautiously inside snug burrows long past genuine spring arrival",
        "Sharp black nose tests pale noon air quietly before casting bright snow shadow. Prudent patience syncs daring venture cleanly beside natural seasonal tides.",
    ),
    RawSabianEntry(
        "Sea Gulls Soaring Effortlessly Close Beside Outbound Steamer",
        "Opportunistic Joy",
        "Staying alertly buoyant smoothly alongside shifting collective ventures",
        "Scavenging endlessly behind bigger minds without building independent wings",
        "Sleek white wings tilt gracefully along salt wakes ready whenever generous bounty lifts. Agile confidence thrives cheerfully wherever movement opens lively skies.",
    ),
    RawSabianEntry(
        "Silent Crowds Gathering Under Dawn Horizon For Sunrise Hymn",
        "Shared Transcendence",
        "Aligning eager private ideals peacefully inside uplifting open ritual",
        "Reducing living wonder cleanly into stale choreographed holiday display",
        "Cool misty grass cradles thousands standing calmly westward until golden sun breaks cleanly. Collective reverence awakens enduring joyful courage together under open air.",
    ),
    RawSabianEntry(
        "Sunburned Children Playing In Crisp Straw Hats Along Surf",
        "Protected Innocence",
        "Exploring vast sunny landscapes bravely under sensible humble shield",
        "Charging rashly past wise protection purely out of eager impulse",
        "Broad woven brims shield bright curious eyes laughing safely beside crashing white tide. Wise optimism shields vulnerable seekers gently across boundless bright skies.",
    ),
    RawSabianEntry(
        "Flock Of Wild Pelicans Gliding Calmly Along Warm Sandbars",
        "Adaptive Stewardship",
        "Balancing generous nurture calmly alongside natural ecological displacement",
        "Consuming limited shared waters blindly without checking future shores",
        "Heavy bills rest cleanly along buoyant wings sweeping calmly past bright coastal shallows. Patient community resourcefulness keeps hungry young thriving gently anywhere.",
    ),
    RawSabianEntry(
        "Men Cutting Clean Cold Blocks Across Clear Frozen Pond",
        "Provident Discipline",
        "Harvesting harsh seasonal rigors patiently to preserve future comfort",
        "Freezing vital generous spontaneity endlessly into stacked cold chunks",
        "Crisp iron saws slice emerald clear blocks cleanly while winter still holds firm lakes. Forward-looking discipline packs difficult seasons safely toward warm summer relief.",
    ),
    RawSabianEntry(
        "Young Companion Reading Bright Playfully Balanced Spectacles",
        "Humble Inquiry",
        "Borrowing clear perspective joyfully without cynical elder vanity",
        "Mocking serious hard-won wisdom smugly before understanding half",
        "Oversized tortoiseshell frames balance gently across freckled cheeks studying thick crisp leaves. Eager youthful mind delights playfully in testing vast seasoned frameworks.",
    ),
    RawSabianEntry(
        "Quiet Street Laundry Hummed Warmly Along Brick Back Alleys",
        "Practical Integration",
        "Bridging lofty philosophical flights peacefully inside humble honest chores",
        "Sneering coolly at mundane neighborhood survival as beneath high calling",
        "Steaming cotton shirts drape neatly along cheerful sunlit wooden lines behind shops. True wisdom brings calm dignity cleanly into ordinary modest neighborhoods.",
    ),
    RawSabianEntry(
        "Earnest Immigrants Taking Solemn Oath Beside Open Harbor",
        "Chosen Commitment",
        "Embracing demanding new civic ideals joyfully with wholehearted resolve",
        "Trading core honest heritage away uncritically for shallow welcome",
        "Uplifted steady hands speak clear vows honestly under tall copper lamps near docks. Bold vision proves noble whenever aspiration marries sturdy legal responsibility.",
    ),
    RawSabianEntry(
        "Bright Bluebird Resting Quietly Upon Rustic Fence Post",
        "Serene Blessing",
        "Welcoming ordinary everyday sweetness calmly right beside humble roads",
        "Chasing shimmering distant horizons blindly past kindness near home",
        "Vibrant azure wings fold quietly across weathered cedar rails warming calm country air. Simple contentment shines effortlessly once wandering hope settles clean roots.",
    ),
    RawSabianEntry(
        "Robust Young Boy Riding Briskly Upon Painted Hobbyhorse",
        "Rehearsed Valor",
        "Practicing bold adventurous posture safely inside playful imagination",
        "Mistaking fierce rocking motion on porch boards for real open road miles",
        "Sturdy painted wood rocks excitedly underneath bright sparkling dreams across sunny floors. Playful rehearsal strengthens brave confident focus cleanly before true saddles.",
    ),
    RawSabianEntry(
        "Crisp Flag Bearer Stepping Boldly Across Smoke-Hazed Field",
        "Unflinching Ideal",
        "Holding luminous standards steadily aloft despite confusing outer fog",
        "Charging recklessly toward empty banners long past strategic sense",
        "Clear bright emblem snaps proudly overhead clarifying uncertain scattered ranks immediately. Steadfast devotion inspires shaken allies calmly amidst noisy chaos.",
    ),
    RawSabianEntry(
        "Patient Sculptor Carving Living Warmth From Cool Marble",
        "Applied Vision",
        "Shaping fluid inspired visions slowly through steady concrete labor",
        "Expecting noble marble monuments cleanly without blistered hammer strokes",
        "Fine dusty mallet taps release poised graceful shoulder slowly from solid grey block. Lasting art marries soaring conviction calmly onto patient gritty dust.",
    ),
    RawSabianEntry(
        "Ancient Stone Bridge Spanning Calm Sparkling Mountain Stream",
        "Enduring Accord",
        "Linking timeless structural skill serenely across fresh lively generations",
        "Refusing overdue safety inspection purely out of stiff nostalgic respect",
        "Moss-tufted granite arches carry gentle traffic evenly above leaping clear trout pools. True mastery joins wild natural flow cleanly beside enduring human form.",
    ),
    RawSabianEntry(
        "Dusty Boys Mowing Expansive Neat Grass Across Sunlit Lawn",
        "Constructive Order",
        "Trimming sprawling buoyant impulses cleanly into welcoming civic beauty",
        "Clipping bold quirky shoots down flat simply to conform with neighborhood glare",
        "Rhythmic blades turn tangled summer weeds calmly into striped fragrant green velvet lawns. Humble cheerful sweat transforms boundless enthusiasm cleanly into shared beauty.",
    ),
    RawSabianEntry(
        "Solemn Pontiff Blessing Reverent Throngs From High Balcony",
        "Stewardship Of Meaning",
        "Mediating timeless sacred coherence humbly before searching diverse crowds",
        "Claiming personal infallibility stiffly above living moral conscience",
        "White robes lift measured hands gently over silent sunlit cobbles gathering open hearts. Highest philosophical vision peaks smoothly inside generous humble blessing.",
    ),
];

const CAPRICORN_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Indigenous Elder Seeking Public Leadership Recognition Calmly",
        "Earned Stewardship",
        "Stepping forth patiently with collective authority when season ripens",
        "Using traditional standing arrogantly to dismiss fresh voices",
        "Seasoned wisdom ascends civic platforms claiming just executive mandate after quiet preparation. Authentic leadership shoulders weighty institutional trust without nervous pride.",
    ),
    RawSabianEntry(
        "Three Tall Stained-Glass Rose Windows Shining Beneath Vaults",
        "Triune Radiance",
        "Holding material duty, intellect, and reverence peacefully in balance",
        "Treating somber vaulted beauty strictly as cold museum relic",
        "Ruby, sapphire, and gold panes translate noon glare into serene living cathedral mosaic. Durable order elevates everyday stone whenever light enters gracefully.",
    ),
    RawSabianEntry(
        "Soul Longing Deeply For Concrete Earthly Manifestation",
        "Dynamic Incarnation",
        "Accepting dense physical limitations eagerly for creative leverage",
        "Evading messy earthly constraints inside abstract wishful theory",
        "Pure intent presses gently downward toward winter frost asking sturdy form and measurable labor. Concrete growth begins the moment spirit stops dodging limits.",
    ),
    RawSabianEntry(
        "United Crew Boarding Spacious Canoe Across Open Lagoon",
        "Unified Venture",
        "Harmonizing diverse oars seamlessly behind clear common destination",
        "Coasting idly mid-channel waiting on neighbors to paddle first",
        "Steady wooden paddles slice calm amber reflections synchronously toward clear distant banks. Collective alignment makes daunting crossings surprisingly effortless and swift.",
    ),
    RawSabianEntry(
        "Fiery Tribal Dancers Circling Crackling Bonfire In Shadows",
        "Primal Mobilization",
        "Igniting disciplined focused zeal responsibly before demanding climbs",
        "Working anxious herd passion blindly into ruthless scapegoating",
        "Rhythmic heelbeats hammer frozen turf circling bright sparks rising cleanly toward dark stars. Shared vital ardor gathers courage straight into practical collective resolve.",
    ),
    RawSabianEntry(
        "Ten Solid Hewn Logs Guarding Quiet Dark Woodland Archway",
        "Structural Threshold",
        "Respecting sober serious boundaries marking sacred civil passages",
        "Setting bleak intimidating barriers purely to hoard petty rank",
        "Heavy timber pillars frame cool mossy trails welcoming pilgrims cleanly past careless distraction. Solid commitment turns crossing into lasting earnest covenant.",
    ),
    RawSabianEntry(
        "Veiled Messenger Voicing Quiet Oracles In Candlelit Silence",
        "Focused Channel",
        "Subordinating noisy personal vanity cleanly to lucid institutional clarity",
        "Masking hollow arbitrary decrees behind dramatic cryptic shrouds",
        "Still shrouded figure transmits measured essential truth plainly across shadowed chambers. True discernment honors collective need well above passing personal flair.",
    ),
    RawSabianEntry(
        "Flock Of Joyful Canaries Filling Sunlit Conservatory With Song",
        "Cultivated Delight",
        "Blending orderly patient maintenance happily with bright living warmth",
        "Locking sparkling spontaneous talent permanently inside tidy glass cages",
        "Crisp winter sun filters over lush ferns echoing joyful silver trills across calm panes. Careful civic architecture blooms warmly once trust lives safely inside.",
    ),
    RawSabianEntry(
        "Sacred Angel Carrying Harp Quietly Along Quiet Hillside",
        "Resonant Craft",
        "Balancing tireless executive ambition peacefully with restorative grace",
        "Dropping grounded responsibilities prematurely to pluck heavenly daydreams",
        "Golden wings rest evenly beside cool moss confirming steady toil sings clearly in deep accord. Real authority softens stony duty continuously with gentle harmonic tone.",
    ),
    RawSabianEntry(
        "Confident Mariner Feeding Hungry Sea Albatross On Open Deck",
        "Trusting Venture",
        "Meeting unfamiliar large forces fearlessly with generous calm poise",
        "Inviting vast reckless burdens carelessly past vessel limits",
        "Calloused steady hands toss cool salt fish upward beside sweeping white wingtips under gray gale. Bold stewardship transforms daunting expanses smoothly into friendly alliance.",
    ),
    RawSabianEntry(
        "Vibrant Pheasants Preening Calmly Upon Expansive Estate Lawns",
        "Cultivated Plenty",
        "Curating refined enduring abundance cleanly inside patient civil order",
        "Parading smug exclusionary wealth loudly before struggling townsfolk",
        "Iridescent plumage flashes serenely through trimmed cedar shadows honoring balanced cultivation. Structured prosperity shines naturally when beauty serves enduring continuity.",
    ),
    RawSabianEntry(
        "Learned Naturalist Lecturing Eager Seekers On Illustrated Flora",
        "Systematic Insight",
        "Organizing sprawling chaotic observation calmly into lucid teachable order",
        "Reducing warm living mystery strictly into dry lifeless taxonomy cards",
        "Crisp ink charts unfold neat family symmetries before rapt quiet seminar rows cleanly. True mastery clarifies complex ecosystems effortlessly without dimming wonder.",
    ),
    RawSabianEntry(
        "Quiet Fire Worshiper Meditating Deeply Before Steadfast Flame",
        "Essential Dedication",
        "Anchoring passing worldly roles inside timeless unchanging core principle",
        "Withdrawing coldly inside stark purity away from warm imperfect neighbors",
        "Motionless silhouette reflects dancing amber flame across patient stone temple flags. Deep enduring resolve stays incorruptible beneath shifting winter weather.",
    ),
    RawSabianEntry(
        "Chiseled Relief Carved Firmly Across Towering Granite Facade",
        "Enduring Monument",
        "Building patient principled contributions meant clearly to outlast trends",
        "Worshiping frozen rigid monuments while suffocating living reform",
        "Deep steady chiseling sets noble quiet likeness smoothly into ageless grey stone. Worthy achievements engrave clean lasting benchmarks effortlessly into common memory.",
    ),
    RawSabianEntry(
        "Clean Children's Infirmary Ward Laden With Bright Toys",
        "Protective Provision",
        "Marshaling serious institutional competence warmly toward tender fragile needs",
        "Burying cold neglect softly under loud seasonal charity gifts",
        "Ordered sunny sills brace tidy wooden cars, soft bears, and crisp white quilts calmly. Mature social structure shines finest protecting vulnerable small lives silently.",
    ),
    RawSabianEntry(
        "School Playground Bursting With Vigorous Energetic Games",
        "Egalitarian Vigor",
        "Maintaining lively fair playgrounds evenly inside sturdy structured institutions",
        "Controlling playful spontaneous joy rigidly through harsh petty whistles",
        "Crisp autumn boots raise cheerful dust clouds beside neat brick arches after steady lessons. Healthy rigor needs active exuberant breath every afternoon.",
    ),
    RawSabianEntry(
        "Reserved Listener Relaxing Unselfconsciously Beneath Clear Sun",
        "Natural Liberation",
        "Shedding stiff formal armor cleanly when authentic safety allows",
        "Blurting raw unexamined impulses clumsily across unprepared neighbors",
        "Cool smooth pebbles brace quiet shoulders drinking pure restorative sunlight unguarded cleanly. Real authority eventually relaxes past status straight into natural dignity.",
    ),
    RawSabianEntry(
        "Proud Banner Snap-Lifted Steadily Over Outpost Garrison",
        "Guarded Sovereignty",
        "Maintaining vigilant clean accountability reliably across far borders",
        "Enforcing heavy-handed authoritarian rule far past real public service",
        "Weathered cloth snaps smartly across brisk desert winds affirming steady civic covenant cleanly. Clear visible boundaries allow peaceful neighbors quietly to sleep well.",
    ),
    RawSabianEntry(
        "Resourceful Child Hauling Generous Market Basket Across Street",
        "Early Responsibility",
        "Mastering real practical contribution steadily well ahead of bare age",
        "Overloading delicate youth prematurely with crushing grim adult worry",
        "Small steady fingers curl solidly around heavy wicker handles threading busy cobbles cleanly. Cheerful usefulness plants crisp durable confidence cleanly right at noon.",
    ),
    RawSabianEntry(
        "Hidden Ensemble Lifting Joyous Choral Song Inside Gallery",
        "Unsung Harmony",
        "Contributing essential beauty whole-heartedly without demanding loud spotlights",
        "Hiding quietly inside anonymity solely out of fearful self-doubt",
        "Rich unseen cadence floats gently downward filling towering nave stone with radiant peace. Pure excellence blossoms naturally once service forgets petty personal vanity.",
    ),
    RawSabianEntry(
        "Balanced Relay Runners Passing Baton Cleanly Along Track",
        "Coordinated Continuity",
        "Synchronizing fierce swift individual effort seamlessly across common teams",
        "Dropping shared trust impatiently to claim solo grandstand sprint credit",
        "Smooth practiced wrists trade gleaming baton cleanly in mid-stride without losing speed. Mature mastery transforms personal prowess cleanly into unbroken institutional momentum.",
    ),
    RawSabianEntry(
        "Veteran General Accepting Noble Defeat With Dignified Calm",
        "Magnanimous Graciousness",
        "Honoring larger historic shifts calmly past personal bruised prestige",
        "Nursing bitter vengeful grudges secretly behind courteous crisp salutes",
        "Calm weathered posture delivers gleaming sword hilt crisply without flinch or noisy lament. True nobility outgrows transient victory completely through unwavering poise.",
    ),
    RawSabianEntry(
        "Two Brave Soldiers Receiving Citations Quietly After Hard Campaign",
        "Verified Valor",
        "Accepting public recognition strictly for faithful duty completed",
        "Exaggerating modest shared sacrifice loudly for hollow social leverage",
        "Crisp dark wool stands straight beside calm plaza fountain honoring shared courage cleanly. Solid endurance validates personal character silently through concrete action.",
    ),
    RawSabianEntry(
        "Contemplative Pilgrim Stepping Quietly Through Cloister Doorway",
        "Dedicated Retreat",
        "Channelling ripe worldly proficiency serenely into deep lasting renewal",
        "Fleeing difficult relational responsibility hastily inside hollow rigid vows",
        "Cool cedar doors fold gently inward sealing outer market roar past quiet stone courtyard. Seasoned spirit chooses deliberate stillness calmly over empty bustle.",
    ),
    RawSabianEntry(
        "Fine Merchant Spreading Woven Oriental Rugs Across Warm Timber",
        "Discerning Exchange",
        "Appreciating intricate cumulative craftsmanship smoothly inside fair clear markets",
        "Reducing delicate centuries of soul-work strictly to cold barter prices",
        "Rich madder wool patterns gleam cleanly in calm daylight framing timeless human skill. Honest commerce distributes enduring beauty respectfully across diverse homes.",
    ),
    RawSabianEntry(
        "Ethereal Water Sprite Dancing Gracefully Through Mountain Falls",
        "Elusive Joy",
        "Refreshing stern granite enterprise playfully through light spontaneous shimmer",
        "Evaporating crisp reliable plans carelessly whenever whim whistles softly",
        "Silver rainbow mist wraps soaring drops gracefully over roaring sheer limestone ledges cleanly. Living order stays supple wherever wonder dances safely across cool stone.",
    ),
    RawSabianEntry(
        "Energetic Climbers Scaling Winding Timber Trails Above Pines",
        "Patient Ascent",
        "Treating lofty lifelong goals calmly step by measured uphill step",
        "Racing carelessly past dizzy scree strictly to plant loud premature flags",
        "Sturdy hobnailed leather bites mossy granite switchbacks cleanly under widening pale blue light. Enduring progress celebrates honest steady breath every careful mile.",
    ),
    RawSabianEntry(
        "Spacious Sanctuary Aviary Bursting With Confident Native Birds",
        "Harmonious Pluralism",
        "Holding diverse distinct voices peacefully inside sturdy supportive shelter",
        "Caging wild lively curiosity under polite stifling administrative surveillance",
        "High lattice arches catch crisp noon sun framing brilliant songs safely across lush canopies cleanly. Wise governance protects colorful authentic freedom harmoniously together.",
    ),
    RawSabianEntry(
        "Warm Household Gathering Cheerfully Around Crisp Reading Tea",
        "Unassuming Nurture",
        "Finding restorative simple resonance smoothly inside gentle private literacy",
        "Turning light shared reading clubs smugly into passive idle rumor mills",
        "Porcelain steam curls gently beside crackling birch logs as thoughtful pages settle tired nerves cleanly. Quiet wisdom flourishes effortlessly around modest steady hospitality.",
    ),
    RawSabianEntry(
        "Boardroom Executives Aligning Secret Policy Smoothly In Dusk",
        "Coordinated Governance",
        "Guiding far-reaching complex operations cleanly with sober ethical prudence",
        "Concentrating opaque unchecked leverage tightly inside insulated private cliques",
        "Crisp leather portfolios rest evenly beneath calm green lamps weighting long national trajectories. Responsible leadership channels consolidated skill serenely into durable public balance.",
    ),
];

const AQUARIUS_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Historic Mission Sanctuary Gleaming White Under Desert Sun",
        "Visionary Foundation",
        "Translating progressive ideals steadily into durable accessible public shelter",
        "Enforcing cold rigid institutional dogma inside austere adobe walls",
        "Tall clean plaster towers rise boldly past arid mesquite affirming open future charity cleanly. Enduring reform roots lofty humanism safely inside tangible neighborhood stone.",
    ),
    RawSabianEntry(
        "Unexpected Tropical Cloudburst Catching Bustling Markets Openly",
        "Clearing Shock",
        "Greeting sudden liberating disruptions flexibly without stale territorial panic",
        "Clinging frantically onto brittle umbrellas long after clear storms wash cobbles",
        "Fierce warm rain clears stifling noon haze suddenly across awning-lined square stones. Sudden awakening refreshes stagnant collective routines briskly onward.",
    ),
    RawSabianEntry(
        "Bold Seaman Stepping Decisively Past Rigid Fleet Command",
        "Autonomous Principle",
        "Choosing individual ethical truth fearlessly past blind institutional loyalty",
        "Walking out rashly at first uncomfortable discipline solely from vanity",
        "Crisp salt air swells canvas chest proudly as firm footsteps leave stifling gun deck cleanly. Courageous conscience honors clear humanity well past narrow command ranks.",
    ),
    RawSabianEntry(
        "Patient Healer Warming Stiff Hands Gently Beside Healing Altar",
        "Magnetic Empathy",
        "Channeling quiet compassionate vitality cleanly past rigid narrow orthodoxies",
        "Claiming miraculous mystical ego powers loudly past humble clean service",
        "Warm steady palms gather calm presence smoothly before distressed quiet brow lines. Focused goodwill bridges rational medicine gently with subtle restorative presence.",
    ),
    RawSabianEntry(
        "Honored Ancestors Council Guiding Young Innovators Cleanly",
        "Stewarded Lineage",
        "Rooting bold forward-looking experiments safely inside earned generational wisdom",
        "Borrowing stale ancestral authority lazily to silence sharp courageous youth",
        "Serene elders listen patiently around broad wooden council tables without harsh sneer. Wise innovation stands far taller beside grateful unbroken continuity.",
    ),
    RawSabianEntry(
        "Masked Players Stepping Through Torchlit Masquerade Ball",
        "Fluid Perspective",
        "Exploring unconventional communal roles playfully past stiff habit",
        "Hiding real honest accountability permanently behind theatrical cynical masks",
        "Warm velvet dominoes and bright lantern sparks allow stiff citizens candid lightness calmly. Creative imagination tests fresh social arrangements gracefully amidst joyful color.",
    ),
    RawSabianEntry(
        "New Child Entering Daylight Carrying Steady Quiet Autonomy",
        "Fresh Individuality",
        "Honoring unique emergent perspective warmly past rigid tribal expectation",
        "Detaching coldly from tender familial care under stiff aloof pride",
        "Cool open eyes drink fresh sky clearly unburdened by worn stale ancestral feuds cleanly. Progressive growth begins calmly whenever genuine original presence greets sun.",
    ),
    RawSabianEntry(
        "Crisp Wax Figures Poised Unblinking Inside Bright Gallery",
        "Archetypal Contrast",
        "Studying historical prototypes objectively to refine living future form",
        "Mistaking lifeless glossy ideological puppets smoothly for vibrant human life",
        "Painted glass stares cleanly through sunlit halls holding vivid frozen epochs neatly still. Detached observation learns past patterns smoothly before stepping free onward.",
    ),
    RawSabianEntry(
        "Swift Banner Shifting Smoothly Into Piercing Golden Eagle",
        "Living Ideal",
        "Elevating abstract humanitarian slogans courageously into keen live action",
        "Letting fierce proud abstract principles justify cold ruthless flight overhead",
        "Broad rustling wings leap straight out past stitched cloth lifting ideals cleanly into brisk sun. Authentic progress translates tidy theory swiftly into daring clear motion.",
    ),
    RawSabianEntry(
        "Temporary Achievement Left Calmly Past Rising Creative Path",
        "Transient Form",
        "Holding passing applause lightly before continuing genuine work",
        "Resting complacently atop stale early laurels while living insight stalls",
        "Crisp garlands rest peacefully upon clean stone steps behind tireless climbing footsteps cleanly. True originality keeps fresh curiosity hungry long after honors fade.",
    ),
    RawSabianEntry(
        "Quiet Inspirer Greeting Calm Solitary Epiphany At Dawn",
        "Focused Originality",
        "Honoring direct inner intuition humbly through quiet disciplined craft",
        "Confusing lonely eccentric isolation automatically with genuine cosmic mandate",
        "Clean crisp morning sunlight fills small white room around peaceful motionless concentration cleanly. Authentic innovation awakens softly past loud crowd clamor into lucid purpose.",
    ),
    RawSabianEntry(
        "Ascending Escalator Carrying Citizens Serenely Across Tiers",
        "Organic Evolution",
        "Accepting natural hierarchical stages patiently as broad development rises",
        "Looking snootily down across lower terraces from smooth unearned landings",
        "Quiet brass steps ascend effortlessly past diverse bright bustling mezzanine decks calmly. Clear perspective honors steady progressive mastery without sneering at starters.",
    ),
    RawSabianEntry(
        "Precision Barometer Registering Clean Pressure Turns Silently",
        "Atmospheric Foresight",
        "Detecting subtle collective shifts steadily well ahead of public storm",
        "Stressing anxiously over every millimeter blip across glass dial lines",
        "Gleaming brass needle nudges gently leftward warning wise captains hours before clouds break. Calm objective vigilance reads deep real currents smoothly past loud speculation.",
    ),
    RawSabianEntry(
        "Engine Threading Bright Express Coaches Cleanly Through Pass",
        "Breakthrough Efficiency",
        "Pioneering brave direct routes patiently through seemingly impassable stone",
        "Bull-rushing fragile ecological valleys mercilessly for brittle speed",
        "Iron wheels hum cleanly through carved granite galleries uniting distant regions swiftly. Ingenious focused teamwork transforms stiff natural blocks cleanly into open commerce.",
    ),
    RawSabianEntry(
        "Two Lovebirds Singing Soft Duets Above Warm Garden Arbor",
        "Harmonious Synergy",
        "Balancing crisp rational independence warmly with tender affectionate accord",
        "Floating dreamily inside sealed cozy bubble past wide pressing civic care",
        "Bright emerald wings lean serenely together along flowering cedar lattice in noon air. Genuine friendship marries clear personal integrity gently alongside natural delight.",
    ),
    RawSabianEntry(
        "Sharp Executive Organizing Vast Enterprise Smoothly At Desk",
        "Clear Coordination",
        "Translating sprawling visionary ideals competently into reliable lucid logistics",
        "Managing sensitive human companions strictly as interchangeable clean spread rows",
        "Clean fountain pen marks crisp clear timelines bridging distant creative workshops evenly. Vision earns real lasting traction whenever clear executive clarity supports heart.",
    ),
    RawSabianEntry(
        "Alert Watchdog Guarding Quiet Workshop Steadily Through Dark",
        "Principled Vigilance",
        "Protecting delicate communal projects calmly with dependable quiet loyalty",
        "Snapping fiercely at harmless fresh guests purely out of rigid habit",
        "Sharp poised ears scan silent shadowy yards calmly honoring trusted masters inside softly. Loyal integrity keeps vulnerable progressive communities safe cleanly through midnight.",
    ),
    RawSabianEntry(
        "Clear Hand Dropping Hidden Masks Beneath Revealing Light",
        "Unmasked Integrity",
        "Stepping cleanly past slick artificial personas into transparent mutual truth",
        "Tearing fragile vulnerable defenses roughly down in harsh reckless shock",
        "Silken velvet cords slip noiselessly down warm oak floors allowing plain honest eyes clearly. Authentic fellowship grows strong smoothly whenever contrived pretense melts.",
    ),
    RawSabianEntry(
        "Resourceful Forest Crews Containing Fast Advancing Brushfire",
        "Coordinated Crisis",
        "Mobilizing skilled collective calm swiftly around genuine urgent threats",
        "Burning anxious shared goodwill hopelessly out fighting endless tiny sparks",
        "Clear steady trenches and swift water hoses halt roaring amber walls clean before timber town lines. Brotherhood reveals brilliant quiet courage wherever urgent crises test resolve.",
    ),
    RawSabianEntry(
        "Calm White Dove Bearing Fresh Olive Sprig Into Busy City",
        "Peaceful Covenant",
        "Anchoring daring progressive truth gently inside conciliatory gracious goodwill",
        "Appeasing real systemic injustice lightly with cheap decorative peace slogans",
        "Snowy swift wings bank evenly past sandstone towers announcing clear mutual ceasefire cleanly. Lucid idealism succeeds calmly when clear firm courage breathes open forgiveness.",
    ),
    RawSabianEntry(
        "Weary Soul Stepping Calmly Forward After Heavy Devoted Sacrifice",
        "Disillusioned Clarity",
        "Integrating painful hard reality humbly past noble idealized martyrdom",
        "Sinking permanently into cynical cold numbness because grand rescue stalled",
        "Brushed tired shoulders find crisp unexpected quiet comfort waiting right beyond exhausting storm. Honest realism renews quiet compassionate warmth sustainably without naive delusion.",
    ),
    RawSabianEntry(
        "Clean Soft Cushions Waiting Serenely Around Playful Nursery Floor",
        "Protected Growth",
        "Creating gentle forgiving spaces gladly so young minds experiment bravely",
        "Cushioning tough essential natural feedback perpetually away from maturing choices",
        "Plump bright fabric squares frame wide sunny rugs keeping clumsy first tumbles light and painless. Wise progressive community cushions bold beginners respectfully while curiosity strengthens.",
    ),
    RawSabianEntry(
        "Great Shaggy Bear Sitting Calmly Among Children In Park",
        "Gentle Strength",
        "Subordinating massive latent force patiently into reassuring playful warmth",
        "Performing clumsy gentle tricks solely to pacify scared critics",
        "Mighty broad paws rest harmlessly upon cool sunlit clover welcoming curious small fingers calmly. True security commands immense power smoothly inside serene harmless poise.",
    ),
    RawSabianEntry(
        "Wise Mentor Transforming Old Habits Cleanly Through Quiet Discipline",
        "Enlightened Autonomy",
        "Liberating raw scattered emotion gracefully through lucid clear self-knowledge",
        "Reigning stiffly over natural playful appetites inside joyless icy rules",
        "Calm measured voice converts swirling turbulent reactions serenely into steady conscious choice. Real freedom matures smoothly wherever disciplined self-awareness governs impulse calmly.",
    ),
    RawSabianEntry(
        "Vivid Morpho Butterfly Ascending Gracefully Through Sunlit Pines",
        "Subtle Metamorphosis",
        "Emerging luminous and clear after patient dark quiet cocooned work",
        "Flitting nervously from idea cleanly into idea without completing real wings",
        "Crisp sapphire wings pump smoothly up warm pine shafts proving transformation completed gracefully. Lucid individuality shines cleanly once patient inward work reaches maturity.",
    ),
    RawSabianEntry(
        "Focused Hydrometer Calibrating Clear Battery Cells Carefully",
        "Clean Calibration",
        "Monitoring subtle energetic balance accurately so creative systems thrive",
        "Diagnosing lively passionate friends coldly by dry voltage gauges",
        "Delicate glass float levels smoothly inside bright amber solution verifying steady charge cleanly. Patient objective attention prevents silent sudden system drain cleanly beforehand.",
    ),
    RawSabianEntry(
        "Delicate Ancient Pottery Shards Preserved Cleanly In Velvet Case",
        "Timeless Fragility",
        "Honoring fragile cultural artifacts patiently as living human bridges",
        "Treating brittle past traditions timidly well past living present usefulness",
        "Painted ochre rims glow softly under cool case light honoring patient distant potter wheels. Reverent attention weaves ancient craft gently into bold modern perspective.",
    ),
    RawSabianEntry(
        "Seasoned Woodsmen Stacking Fresh Split Oak Evenly Under Porch",
        "Foresighted Provision",
        "Converting shared clear foresight calmly into comfortable enduring security",
        "Hoarding anxious private warmth fearfully far past likely winter needs",
        "Crisp fragrant oak billets stand piled tightly in clean geometric tiers beneath eaves smoothly. Pragmatic collective clarity equips whole communities peacefully for harsh cold nights.",
    ),
    RawSabianEntry(
        "Luminous Butterfly Gliding Out Above Calm Shimmering Shell",
        "Clean Release",
        "Detaching gracefully past outgrown old enclosures toward bright open air",
        "Breaking delicate transformative shelters hastily long before dry wings set",
        "Shimmering silver wings balance cleanly over golden husk ready strictly toward broad sunlit pastures. Completed personal integration rises lightly forward leaving heavy noise cleanly behind.",
    ),
    RawSabianEntry(
        "Deep Radiant Field Rising Quietly Past Moonlit Hillcrests",
        "Cosmic Fellowship",
        "Recognizing shared luminous kinship seamlessly past arbitrary personal borders",
        "Losing concrete daily ground commitments completely inside vast cosmic drift",
        "Endless sparkling clover valleys breathe serenely beneath pale cool constellations honoring unified presence. Individual light fulfills itself calmly through graceful open shared service.",
    ),
];

const PISCES_ENTRIES: [RawSabianEntry; 30] = [
    RawSabianEntry(
        "Bustling Morning Harbour Crowd Trading Catch From Fresh Boats",
        "Communal Exchange",
        "Weaving rich collective abundance seamlessly across open shores",
        "Drowning delicate personal intuition amidst noisy speculative market clamor",
        "Sunlit canvas baskets brim cleanly with gleaming silver catch amidst bright wooden docks. Boundless life flows smoothly whenever diverse neighbors share bountiful harvest openly.",
    ),
    RawSabianEntry(
        "Alert Red Squirrel Darting Swiftly Above Sheltered Oak Branches",
        "Watchful Foresight",
        "Balancing fluid intuitive sensitivity wisely beside nimble careful readiness",
        "Obsessing timidly over frantic protective stores past calm gentle abundance",
        "Flickering russet tail vanishes deftly past mossy forks guarding winter hazel reserves cleanly. Quick instinctive prudence keeps tender empathetic hearts grounded quietly through storms.",
    ),
    RawSabianEntry(
        "Ancient Petrified Redwood Stands Monumental Above Sandy Wash",
        "Immortal Witness",
        "Holding ageless silent structural wisdom calmly past shifting fleeting eras",
        "Turning stiffly impervious to tender living growth like dead cold stone",
        "Mineral-hardened trunk rings gleam smoothly under pale desert skies recording endless epochs faithfully. Patient persistence remembers deep organic endurance far outlives stormy seasons.",
    ),
    RawSabianEntry(
        "Dense Traffic Crawling Patiently Along Narrow Coastal Isthmus",
        "Shared Passage",
        "Coordinating diverse journeys calmly across tight natural bottlenecks seamlessly",
        "Stalling stubbornly mid-bridge complaining loudly about common fellow travelers",
        "Gleaming bumpers curve slowly between foaming teal sea bays linking separate vast territories calmly. Generous patience turns cramped crucial crossings safely toward wide open ground.",
    ),
    RawSabianEntry(
        "Festive Parish Bazaar Warming Sunny Courtyard With Shared Crafts",
        "Compassion In Action",
        "Channeling subtle soulful inspiration joyfully into warm practical neighborhood care",
        "Trading authentic quiet devotion cheaply into noisy shallow fundraising display",
        "Bright striped booths share home-baked loaves, quilts, and cheerful laughter outside calm stone steps. Spiritual insight shines cleanest warming concrete ordinary community tables smoothly.",
    ),
    RawSabianEntry(
        "Formal Officers Marching Crisp Parade Lines Across Public Square",
        "Devoted Discipline",
        "Expressing deep personal honor cleanly through faithful courageous collective service",
        "Surrendering independent conscience completely beneath flashy stiff uniform pride",
        "Clean brass buttons gleam smoothly beside white gloves embodying trustworthy selfless public courage. Noble aspiration commits freely to sturdy dependable social protection cleanly.",
    ),
    RawSabianEntry(
        "Splendid Wooden Cross Standing Steadily Amidst Crashing Tide Rocks",
        "Unwavering Grace",
        "Anchoring timeless compassionate truth peacefully inside stormy temporal shores",
        "Performing loud dramatic martyrdom cleanly upon calm safe daylight dunes",
        "Dark timber glistens steadily above cold swirling foam holding calm bearing for weary vessels. Unshakeable spiritual grounding stays gently luminous past turbulent changing tides.",
    ),
    RawSabianEntry(
        "Youthful Bugler Sounding Bright Reverie Across Waking Valley Camp",
        "Timely Awakening",
        "Issuing clear inspiring calls cleanly whenever sleeping collective vigor stalls",
        "Sounding frantic empty alarms perpetually to relish attention",
        "Gleaming brass horn catches early sun lifting bright crisp notes past misted canvas tents cleanly. Timely inspired truth summons dormant ideals crisply into lively fresh action.",
    ),
    RawSabianEntry(
        "Focused Jockey Urging Swift Thoroughbred Cleanly Down Final Furlong",
        "Aligned Momentum",
        "Trusting complete intuitive union smoothly with surging natural destiny cleanly",
        "Driving exhausted faithful vitality cruelly for petty silver trophies",
        "Silken racing colors hug low streamlined mane cleaving swift sunlit air toward finish line. Peak spiritual momentum unites clear light balance calmly with raw tireless stride.",
    ),
    RawSabianEntry(
        "Bold Aviator Ascending Calmly Out Through Heavy Gray Fog Banks",
        "Transcendent Lift",
        "Rising patiently past dense temporal confusion smoothly into clear sunlit sky",
        "Dodging grounded messy human obligations perpetually by floating above clouds",
        "Steadfast spinning propeller pierces clammy low ceilings suddenly breaking into blazing sapphire daylight cleanly. Clear perspective lifts faithful focus squarely past murky prevailing gloom cleanly.",
    ),
    RawSabianEntry(
        "Quiet Pilgrims Ascending Steep Narrow Mountain Path Together",
        "Shared Quest",
        "Walking challenging inward pathways serenely alongside steady earnest companions",
        "Judging slower struggling companions harshly down rocky stony climbs",
        "Worn walking sticks tap steady cadence upward past crisp pine wind beneath silent granite heights. True illumination shares steep climbing patiently with equally eager souls calmly.",
    ),
    RawSabianEntry(
        "Silent Conclave Weighing New Initiates Beneath Calm Temple Lamps",
        "Threshold Verification",
        "Testing quiet genuine readiness gently before trusting sacred civic tasks",
        "Guarding exclusive insider clubs smugly through cold arbitrary hazing tests",
        "Measured warm eyes look plainly past polished speech searching calm genuine integrity quietly. Sacred trust welcomes earnest seekers gently once quiet motive rings clean.",
    ),
    RawSabianEntry(
        "Ancient Gleaming Sword Resting Calmly Inside Quiet Velvet Alcove",
        "Consecrated Might",
        "Yielding fierce combative sharpness serenely unto peaceful lasting honor",
        "Worshiping dusty old militarist glories passively rather than mending live justice",
        "Balanced tempered steel catches soft filtered sun testifying clearly to battles already resolved cleanly. Ripened courage preserves disciplined sharpness quietly without restless appetite for war.",
    ),
    RawSabianEntry(
        "Dignified Lady Wrapped Warmly Inside Fine Autumn Fox Shawl",
        "Refined Resilience",
        "Wearing hard-won emotional poise graciously amidst cool sophisticated circles",
        "Cloaking cold calculating detachment suavely inside flattering sleek manners",
        "Soft chestnut fur frames poised composed features welcoming chilly dusk breeze effortlessly. Seasoned grace protects tender keen perception gracefully inside demanding salons.",
    ),
    RawSabianEntry(
        "Crisp Commander Inspecting Sharp Loyal Ranks Before Dawn Duty",
        "Readied Conscience",
        "Marshaling calm inner forces quietly before clear decisive moments",
        "Treating warm living comrades ruthlessly as silent parade pieces",
        "Sharp decisive glances confirm balanced supplies and steady calm resolve along dawn cobbles cleanly. Inspired devotion unites careful preparation smoothly with fearless action.",
    ),
    RawSabianEntry(
        "Stream Of Bright Inspiration Pouring Freely From Quiet Artist Studio",
        "Clear Channel",
        "Allowing unforced authentic creativity flow gently through disciplined craft smoothly",
        "Waiting passively for mystical lightning indefinitely instead of lifting brushes daily",
        "Clean sunlit watercolors dance naturally along smooth cotton paper as subtle insights settle effortlessly. Receptive quiet joy harvests deep universal currents cleanly onto durable paper.",
    ),
    RawSabianEntry(
        "Colorful Easter Promenade Strolling Cheerfully Under Spring Elms",
        "Shared Renewal",
        "Celebrating seasonal spiritual rebirth cheerfully inside welcoming everyday crowds",
        "Reducing deep sacred transformation strictly to flashy shallow Sunday finery",
        "Pastel ribbons and bright straw boaters swirl happily down sunlit gravel aisles greeting warm air. Joyful renewal unites deep sacred promise peacefully with common community cheer.",
    ),
    RawSabianEntry(
        "Vast Open Tent Framing Excited Crowds Beneath Glowing Spotlight",
        "Magnetic Witness",
        "Sharing soaring vivid ideals enthusiastically before broad popular halls",
        "Turning sacred healing truths greedily into manipulative carnival spectacle cleanly",
        "Tall canvas peaks echo delighted gasps and rapt quiet wonder under warm yellow globes cleanly. Generous inspiration draws diverse strangers smoothly into vivid shared enchantment.",
    ),
    RawSabianEntry(
        "Seasoned Master Passing Quiet Essential Torch Unto Trusted Disciple",
        "Unbroken Lineage",
        "Entrusting ripened subtle mastery generously to prepared emerging hands",
        "Controlling grown capable disciples tightly past healthy graduation day",
        "Calm weathered hands close warmly round younger eager fingers sharing quiet essential focus clearly. Living wisdom endures gracefully whenever masters let disciples rise free.",
    ),
    RawSabianEntry(
        "Quiet Supper Table Laid Warmly Beneath Evening Lamps For Friend",
        "Humble Hospitality",
        "Receiving returning weary hearts warmly without heavy sour reproof",
        "Buying shallow anxious affection subtly with heavy elaborate quiet guilt meals",
        "Crisp white cloth and simple steaming bowls shine softly behind parted dusk curtains cleanly. Unconditional gracious kindness restores worn wanderers effortlessly without loud speeches.",
    ),
    RawSabianEntry(
        "Cheerful White Lamb Resting Safely Beneath Watching Tender Child",
        "Pure Innocence",
        "Protecting soft natural wonder tenderly while compassionate intuition deepens",
        "Avoiding firm necessary adult boundaries out of naive fragile sweetness",
        "Cool silver dawn breeze rustles gentle fleece safely beneath caring small brown fingers calmly. Gentle trust preserves soft unspoiled radiance peacefully right beside clear watchful care.",
    ),
    RawSabianEntry(
        "Serene Prophet Descending Mountain Bearing Fresh Clear Tablets",
        "Applied Covenant",
        "Translating peak transcendent truth plainly into clear compassionate law",
        "Hurling rigid harsh stone commandments angrily across bewildered imperfect towns",
        "Glowing tranquil eyes bring simple luminous ethical clarity smoothly straight into waiting valley camps. Highest insight completes its circuit warmly when common daily life grows fairer cleanly.",
    ),
    RawSabianEntry(
        "Quiet Materializing Seance Casting Luminous Subtle Shapes Gently",
        "Ethereal Bridge",
        "Respecting delicate borderlands between subtle faith and dense tangible proof",
        "Surrendering clear rational stewardship blindly toward eerie ungrounded ghostly whim",
        "Calm joined hands ring quiet parlor round oak table glimpsing faint luminous presence gently. Compassionate focus invites subtle realities respectfully whenever sober balance governs cleanly.",
    ),
    RawSabianEntry(
        "Quiet Settled Island Welcoming Tired Mariners After Far Crossings",
        "Peaceful Haven",
        "Offering gentle rooted refuge serenely beyond long restless odysseys",
        "Drifting permanently apart from shared continental duties inside secluded beach bliss",
        "Fragrant palms bend peacefully above emerald lagoons welcoming calm anchored sails gracefully at twilight. Gentle wholeness unites rich diverse inner shores smoothly into serene enduring sanctuary.",
    ),
    RawSabianEntry(
        "Purified Conscience Stepping Freshly Past Outgrown Old Structures",
        "Clean Reorientation",
        "Letting obsolete formal scaffolding fall cleanly once authentic clarity settles",
        "Smashing useful gentle communal institutions recklessly out of restless zeal",
        "Clear brisk morning sweeps hollow dry routines peacefully aside as honest living clarity shines free. True reformation cleanses softly from inner renewal rather than bitter force.",
    ),
    RawSabianEntry(
        "Silver Crescent Rising Softly Splitting Clear Pale Twilight Sky",
        "Focused Newness",
        "Committing subtle unified intention quietly onto clear emerging fresh cycles",
        "Shattering promising new paths hastily through divided restless mood swings",
        "Sharp silver sickle divides indigo dusk clouds quietly announcing clean emerging cycle cleanly. Subtle quiet resolve sets coherent direction effortlessly long before bright daylight breaks.",
    ),
    RawSabianEntry(
        "Full Harvest Moon Flooding Quiet Ripened Fields In Amber Light",
        "Fruitful Completion",
        "Harvesting patient cyclical dedication generously in serene gratitude",
        "Gorging complacently past late autumn frost while next spring soil sits barren",
        "Golden heavy orb illuminates stacked amber sheaves softly confirming slow faithful labor blessed calmly. Ripened spirit illuminates generous abundance calmly right across completed fields.",
    ),
    RawSabianEntry(
        "Luminous Moonlit Garden Glowing Quietly Behind Low Stone Wall",
        "Rich Abundance",
        "Savoring quiet overflowing spiritual fertility serenely without greedy hurry",
        "Drowning steady clear clarity carelessly inside lush passive sensory intoxication",
        "White night-blooming jasmine perfumes cool shadowed terraces gleaming softly beneath silver light. Deep quiet grace flourishes effortlessly when trust opens cleanly past anxious force.",
    ),
    RawSabianEntry(
        "Sunlight Splitting Clean Rainbow Rays Through Carved Prism Crystal",
        "Lucid Analysis",
        "Refracting unified intuitive light clearly into varied practical gifts",
        "Shattering warm organic harmony coldly into isolated dry clinical shards",
        "Cut beveled glass breaks single crisp morning ray calmly across warm oak floor in seven clear hues. Complete consciousness translates boundless unity serenely into luminous distinct service.",
    ),
    RawSabianEntry(
        "Natural Stone Profile Carved Calmly By Wind Against Wide Sky",
        "Timeless Archetype",
        "Releasing personal effort peacefully back into enduring eternal form",
        "Fossilizing living evolving identity stiffly around frozen dramatic self-myth",
        "Ancient weathered cliffs trace silent majestic brow cleanly against infinite shimmering sea horizon. The entire zodiacal pilgrimage settles serenely into quiet unmistakable eternal character.",
    ),
];

fn all_raw_entries() -> [&'static RawSabianEntry; 360] {
    let signs: [&[RawSabianEntry; 30]; 12] = [
        &ARIES_ENTRIES,
        &TAURUS_ENTRIES,
        &GEMINI_ENTRIES,
        &CANCER_ENTRIES,
        &LEO_ENTRIES,
        &VIRGO_ENTRIES,
        &LIBRA_ENTRIES,
        &SCORPIO_ENTRIES,
        &SAGITTARIUS_ENTRIES,
        &CAPRICORN_ENTRIES,
        &AQUARIUS_ENTRIES,
        &PISCES_ENTRIES,
    ];
    let mut out: [&'static RawSabianEntry; 360] = [&ARIES_ENTRIES[0]; 360];
    let mut k = 0usize;
    for s in signs {
        for item in s.iter() {
            out[k] = item;
            k += 1;
        }
    }
    out
}

fn sign_quarter_label(abs_idx0: u16) -> &'static str {
    match abs_idx0 {
        0..=89 => "Spring • Emergence",
        90..=179 => "Summer • Stabilization",
        180..=269 => "Autumn • Relationship",
        _ => "Winter • Synthesis",
    }
}

fn build_symbol(index: u16) -> Option<SabianSymbol> {
    if !(1..=360).contains(&index) {
        return None;
    }
    let raw_all = all_raw_entries();
    let abs_idx0 = index - 1;
    let raw = raw_all[abs_idx0 as usize];

    let sign_idx = (abs_idx0 / 30) as usize;
    let deg = ((abs_idx0 % 30) + 1) as u8;
    let sign_meta = SIGN_PLATES[sign_idx];

    let pol_idx0 = (abs_idx0 + 180) % 360;
    let pol_index = pol_idx0 + 1;
    let pol_raw = raw_all[pol_idx0 as usize];
    let pol_sign_idx = (pol_idx0 / 30) as usize;
    let pol_deg = ((pol_idx0 % 30) + 1) as u8;
    let pol_sign = SIGN_PLATES[pol_sign_idx];

    let decan = ((deg - 1) / 10) + 1;
    let decan_global_idx0 = (abs_idx0 / 10) as usize;
    let chaldean_face_ruler = CHALDEAN_FACE_RULERS[decan_global_idx0 % 7];

    let scene_number = ((abs_idx0 / 15) + 1) as u8;
    let sequence_number = ((abs_idx0 / 5) + 1) as u8;
    let five_fold_step = ((abs_idx0 % 5) + 1) as u8;
    let five_fold_phase = FIVE_FOLD_PHASES[(five_fold_step - 1) as usize];

    let hemicycle = if index <= 180 {
        "Individualization (Aries–Virgo)"
    } else {
        "Collectivization & Integration (Libra–Pisces)"
    };

    Some(SabianSymbol {
        index,
        sign_index: sign_idx as u8,
        sign: sign_meta.name.to_string(),
        sign_slug: sign_meta.slug.to_string(),
        sign_glyph: sign_meta.glyph.to_string(),
        degree: deg,
        label: format!("{deg}° {}", sign_meta.name),
        slug: format!("kb://sabian/{}-{deg}", sign_meta.slug),
        lon_start_deg: abs_idx0 as f64,
        lon_end_deg: index as f64,
        image_title: raw.0.to_string(),
        keyword: raw.1.to_string(),
        constructive: raw.2.to_string(),
        shadow: raw.3.to_string(),
        interpretation: raw.4.to_string(),
        polarity_index: pol_index,
        polarity_label: format!("{pol_deg}° {}", pol_sign.name),
        polarity_slug: format!("kb://sabian/{}-{pol_deg}", pol_sign.slug),
        polarity_image_title: pol_raw.0.to_string(),
        hemicycle: hemicycle.to_string(),
        quarter: sign_quarter_label(abs_idx0).to_string(),
        scene_number,
        sequence_number,
        five_fold_step,
        five_fold_phase: five_fold_phase.to_string(),
        decan,
        chaldean_face_ruler: chaldean_face_ruler.to_string(),
        image_asset: sign_meta.image_asset.to_string(),
        image_credit: format!(
            "Sidney Hall — Urania's Mirror ({}, London, 1824) • Public Domain",
            sign_meta.plate_title
        ),
        image_source_url: sign_meta.image_source_url.to_string(),
        image_license: "Public Domain (Urania's Mirror, 1824)".to_string(),
    })
}

/// Resolves a zodiac sign token (full name, 3-letter code, alias, or glyph) to `0..=11`.
pub fn parse_sabian_sign_index(raw: &str) -> Option<usize> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    for (idx, meta) in SIGN_PLATES.iter().enumerate() {
        if trimmed == meta.glyph {
            return Some(idx);
        }
    }
    let lower = trimmed.to_ascii_lowercase();
    match lower.as_str() {
        "aries" | "ari" | "ar" => Some(0),
        "taurus" | "tau" | "ta" => Some(1),
        "gemini" | "gem" | "ge" => Some(2),
        "cancer" | "can" | "cnc" | "cn" => Some(3),
        "leo" | "le" => Some(4),
        "virgo" | "vir" | "vi" => Some(5),
        "libra" | "lib" | "li" => Some(6),
        "scorpio" | "scorpius" | "sco" | "sc" => Some(7),
        "sagittarius" | "sag" | "sgr" | "sg" => Some(8),
        "capricorn" | "capricornus" | "cap" | "cp" => Some(9),
        "aquarius" | "aqu" | "aqr" | "aq" => Some(10),
        "pisces" | "pis" | "psc" | "pi" => Some(11),
        _ => None,
    }
}

/// Returns the Sabian Symbol for 1-based ecliptic degree index `1..=360`.
pub fn sabian_by_index(index: u16) -> Option<SabianSymbol> {
    build_symbol(index)
}

/// Returns the Sabian Symbol for `(sign, 1..=30)`.
pub fn sabian_by_sign_degree(sign: &str, degree: u8) -> Option<SabianSymbol> {
    if !(1..=30).contains(&degree) {
        return None;
    }
    let sign_idx = parse_sabian_sign_index(sign)?;
    let abs_index = (sign_idx as u16) * 30 + (degree as u16);
    build_symbol(abs_index)
}

/// Maps any ecliptic longitude (`0°00′–0°59′59″ -> 1° Aries`) using the standard 1-based ceiling convention.
pub fn sabian_for_longitude(lon_deg: f64) -> SabianSymbol {
    let angle = laminar_one::geom::AngleDeg::new(lon_deg);
    let abs_idx0 = (angle.sign_index() as u16) * 30 + (angle.dms().0 as u16).min(29);
    build_symbol(abs_idx0 + 1).expect("Sabian index 1..=360 always valid")
}

/// Parses slugs, URIs, integer indices (`1..=360`), or sign-degree expressions into a 1-based index `1..=360`.
pub fn parse_sabian_ref(raw: &str) -> Option<u16> {
    let cleaned_q = raw.trim().split('?').next().unwrap_or("").trim();
    if cleaned_q.is_empty() {
        return None;
    }
    let mut s = cleaned_q.to_string();
    for prefix in [
        "parabola://v1/knowledge/sabian/",
        "parabola://knowledge/sabian/",
        "parabola://v1/knowledge/",
        "parabola://knowledge/",
        "kb://sabian/",
        "kb://",
        "sabian/",
    ] {
        if s.to_ascii_lowercase().starts_with(prefix) {
            s = s[prefix.len()..].to_string();
            break;
        }
    }
    let s = s.trim_matches('/').trim();
    if s.is_empty() {
        return None;
    }

    if s.chars().all(|c| c.is_ascii_digit()) {
        if let Ok(idx) = s.parse::<u16>() {
            if (1..=360).contains(&idx) {
                return Some(idx);
            }
        }
        return None;
    }

    // Detect zodiac glyph anywhere (e.g. "15°♌", "1°♈", "♈ 1", "15 ♌")
    for (sign_idx, meta) in SIGN_PLATES.iter().enumerate() {
        if let Some(pos) = s.find(meta.glyph) {
            let before = s[..pos].trim();
            let after = s[pos + meta.glyph.len()..].trim();
            let num_part = if !before.is_empty() { before } else { after };
            let digits: String = num_part
                .chars()
                .take_while(|c| c.is_ascii_digit())
                .collect();
            if let Ok(deg) = digits.parse::<u8>() {
                if (1..=30).contains(&deg) {
                    return Some((sign_idx as u16) * 30 + (deg as u16));
                }
            }
        }
    }

    // Split alphanumeric/degree tokens: e.g. "aries-1", "15° Leo", "1 aries", "leo 15"
    let normalized = s.replace('°', " ").replace(['-', '_', ':', '/'], " ");
    let parts: Vec<&str> = normalized.split_whitespace().collect();
    if parts.len() == 2 {
        if let (Some(si), Ok(deg)) = (parse_sabian_sign_index(parts[0]), parts[1].parse::<u8>()) {
            if (1..=30).contains(&deg) {
                return Some((si as u16) * 30 + (deg as u16));
            }
        }
        if let (Ok(deg), Some(si)) = (parts[0].parse::<u8>(), parse_sabian_sign_index(parts[1])) {
            if (1..=30).contains(&deg) {
                return Some((si as u16) * 30 + (deg as u16));
            }
        }
    }

    None
}

/// Returns all 360 Sabian Symbols ordered from `1° Aries` to `30° Pisces`.
pub fn all_sabian_symbols() -> Vec<SabianSymbol> {
    (1..=360).filter_map(build_symbol).collect()
}

/// Lists Sabian Symbols optionally filtered by sign (name/abbr/glyph) and/or free-text query.
pub fn list_sabian_symbols(sign: Option<&str>, query: Option<&str>) -> Vec<SabianSymbol> {
    let sign_filter = sign
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("all"))
        .and_then(parse_sabian_sign_index);
    if let Some(raw_sign) = sign
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("all"))
    {
        if sign_filter.is_none() {
            return Vec::new();
        }
        let _ = raw_sign;
    }
    let q = query
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty());

    all_sabian_symbols()
        .into_iter()
        .filter(|sym| {
            if let Some(si) = sign_filter {
                if sym.sign_index as usize != si {
                    return false;
                }
            }
            if let Some(ref needle) = q {
                let hay = format!(
                    "{} {} {} {} {} {} {} {} {} {}",
                    sym.index,
                    sym.label,
                    sym.slug,
                    sym.image_title,
                    sym.keyword,
                    sym.constructive,
                    sym.shadow,
                    sym.interpretation,
                    sym.polarity_label,
                    sym.chaldean_face_ruler,
                )
                .to_ascii_lowercase();
                if !hay.contains(needle) {
                    return false;
                }
            }
            true
        })
        .collect()
}

/// Returns the standard celestial glyph for a body, angle, or lot name.
pub fn body_glyph_for_name(name: &str) -> &'static str {
    let lower = name.trim().to_ascii_lowercase();
    if lower == "sun" {
        return "☉";
    }
    if lower == "moon" {
        return "☽";
    }
    if lower == "mercury" {
        return "☿";
    }
    if lower == "venus" {
        return "♀";
    }
    if lower == "mars" {
        return "♂";
    }
    if lower == "jupiter" {
        return "♃";
    }
    if lower == "saturn" {
        return "♄";
    }
    if lower == "uranus" {
        return "♅";
    }
    if lower == "neptune" {
        return "♆";
    }
    if lower == "pluto" {
        return "♇";
    }
    if lower.contains("south node") {
        return "☋";
    }
    if lower.contains("node") {
        return "☊";
    }
    if lower.contains("chiron") {
        return "⚷";
    }
    if lower.contains("lilith") {
        return "⚸";
    }
    if lower == "earth" {
        return "♁";
    }
    if lower == "asc" || lower == "ascendant" {
        return "ASC";
    }
    if lower == "mc" || lower == "midheaven" {
        return "MC";
    }
    if lower.contains("fortune") {
        return "⊗";
    }
    "◈"
}

/// Formats an ecliptic longitude (`0°..360°`) as `"15°12′ ♌"` (rounding safely).
pub fn format_ecliptic_dms(lon_deg: f64) -> String {
    let norm = if lon_deg.is_finite() {
        lon_deg.rem_euclid(360.0)
    } else {
        0.0
    };
    let total_arcmin = ((norm * 60.0).round() as i64).rem_euclid(360 * 60);
    let sign_idx = (total_arcmin / (30 * 60)) as usize % 12;
    let in_sign = total_arcmin % (30 * 60);
    let deg = in_sign / 60;
    let min = in_sign % 60;
    format!("{deg}°{min:02}′ {}", SIGN_PLATES[sign_idx].glyph)
}

/// Builds a [`ChartSabianPlacement`] for a chart point.
pub fn chart_placement(point_name: &str, lon_deg: f64) -> ChartSabianPlacement {
    ChartSabianPlacement {
        point_name: point_name.to_string(),
        point_glyph: body_glyph_for_name(point_name).to_string(),
        lon_deg,
        formatted_lon: format_ecliptic_dms(lon_deg),
        symbol: sabian_for_longitude(lon_deg),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn all_360_sabian_symbols_are_unique_complete_and_clean() {
        let all = all_sabian_symbols();
        assert_eq!(all.len(), 360);

        let mut slugs = HashSet::new();
        let mut titles = HashSet::new();
        let mut sign_counts = [0usize; 12];

        for (i, sym) in all.iter().enumerate() {
            let expected_index = (i + 1) as u16;
            assert_eq!(sym.index, expected_index);
            assert!((1..=30).contains(&sym.degree));
            assert!(!sym.image_title.trim().is_empty());
            assert!(!sym.keyword.trim().is_empty());
            assert!(!sym.constructive.trim().is_empty());
            assert!(!sym.shadow.trim().is_empty());
            assert!(!sym.interpretation.trim().is_empty());
            assert!(sym.image_asset.starts_with("assets/knowledge/sabian/"));
            assert!(
                slugs.insert(sym.slug.clone()),
                "Duplicate slug {}",
                sym.slug
            );
            assert!(
                titles.insert(sym.image_title.clone()),
                "Duplicate image_title {}",
                sym.image_title
            );

            // Keep Years-of-Life search assertions clean from accidental Age-42 collisions.
            let combined = format!(
                "{} {} {} {} {}",
                sym.image_title, sym.keyword, sym.constructive, sym.shadow, sym.interpretation
            )
            .to_ascii_lowercase();
            assert!(
                !combined.contains("age 42"),
                "Unexpected 'age 42' in {}",
                sym.label
            );

            sign_counts[sym.sign_index as usize] += 1;

            // Polarity must be a strict 180-degree involution.
            let opp = sabian_by_index(sym.polarity_index).expect("valid polarity");
            assert_eq!(opp.polarity_index, sym.index);
        }

        for count in sign_counts {
            assert_eq!(count, 30);
        }
    }

    #[test]
    fn longitude_mapping_follows_one_based_ceiling_convention() {
        let aries1_a = sabian_for_longitude(0.0);
        assert_eq!(aries1_a.index, 1);
        assert_eq!(aries1_a.label, "1° Aries");
        assert_eq!(aries1_a.decan, 1);
        assert_eq!(aries1_a.chaldean_face_ruler, "Mars");

        let aries1_b = sabian_for_longitude(0.9999);
        assert_eq!(aries1_b.index, 1);
        assert_eq!(aries1_b.label, "1° Aries");

        let aries2 = sabian_for_longitude(1.0);
        assert_eq!(aries2.index, 2);
        assert_eq!(aries2.label, "2° Aries");

        let aries30 = sabian_for_longitude(29.9999);
        assert_eq!(aries30.index, 30);
        assert_eq!(aries30.label, "30° Aries");
        assert_eq!(aries30.decan, 3);
        assert_eq!(aries30.chaldean_face_ruler, "Venus");

        let taurus1 = sabian_for_longitude(30.0);
        assert_eq!(taurus1.index, 31);
        assert_eq!(taurus1.label, "1° Taurus");
        assert_eq!(taurus1.decan, 1);
        assert_eq!(taurus1.chaldean_face_ruler, "Mercury");

        let leo15 = sabian_for_longitude(134.5);
        assert_eq!(leo15.index, 135);
        assert_eq!(leo15.label, "15° Leo");
        assert_eq!(leo15.polarity_label, "15° Aquarius");

        let pisces30 = sabian_for_longitude(359.9999);
        assert_eq!(pisces30.index, 360);
        assert_eq!(pisces30.label, "30° Pisces");

        let wrapped_neg = sabian_for_longitude(-0.01);
        assert_eq!(wrapped_neg.index, 360);
        let wrapped_hi = sabian_for_longitude(720.5);
        assert_eq!(wrapped_hi.index, 1);
    }

    #[test]
    fn parse_sabian_ref_handles_slugs_uris_glyphs_and_indices() {
        assert_eq!(parse_sabian_ref("kb://sabian/aries-1"), Some(1));
        assert_eq!(
            parse_sabian_ref("parabola://v1/knowledge/sabian/leo-15"),
            Some(135)
        );
        assert_eq!(parse_sabian_ref("sabian/pisces-30"), Some(360));
        assert_eq!(parse_sabian_ref("15° Leo"), Some(135));
        assert_eq!(parse_sabian_ref("1°♈"), Some(1));
        assert_eq!(parse_sabian_ref("♌ 15"), Some(135));
        assert_eq!(parse_sabian_ref("135"), Some(135));
        assert_eq!(parse_sabian_ref("0"), None);
        assert_eq!(parse_sabian_ref("361"), None);
        assert_eq!(parse_sabian_ref("aries-31"), None);
    }
}
