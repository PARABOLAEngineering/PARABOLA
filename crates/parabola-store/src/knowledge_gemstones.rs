//! Gemstone lore (`kb://gemstones/…`): ordinary astrological lore, listed under the
//! normal lenses rather than as an adjacent system.
//!
//! The two traditions are kept apart. Western stones (ancient and medieval lists,
//! planetary stones of the lapidaries, the modern jewellers' lists) carry the
//! `medieval` and `modern` lenses; the Navaratna and its substitutes carry `vedic`.
//! Factoids are added to the built-in planet and sign articles under the same lenses.
//!
//! Sources, summarised in PARABOLA's own words: Varahamihira's Brihat Samhita
//! (N. Chidambaram Iyer's 1884 translation, chapters on gems, diamonds, pearls,
//! rubies and emeralds), the owner's scan of *A Complete Book on Gems and Stones*
//! (chapters on types of gems, Varahamihira, colours and zodiac signs), Agrippa's
//! *Three Books of Occult Philosophy* I.23–29, Josephus, and the jewellers' month lists.

use std::sync::OnceLock;

use crate::knowledge_model::{KnowledgeArticle, ScienceFact, TraditionFactoid};

pub const SLUG_PREFIX: &str = "kb://gemstones/";
pub const WESTERN_SLUG: &str = "kb://gemstones/western";
pub const NAVARATNA_SLUG: &str = "kb://gemstones/navaratna";

const WESTERN_LENSES: [&str; 2] = ["medieval", "modern"];
const VEDIC_LENSES: [&str; 1] = ["vedic"];

const HONESTY: &str = "Gemstones are a cultural and symbolic practice. PARABOLA describes what the traditions say; it does not claim that a stone changes health, money or fate, and nothing here is a reason to buy one. Fine stones are expensive, and treated, synthetic and imitation stones are sold widely, often without being declared. If you are curious, you can study the lore, look at stones in a museum, or use a colour, a mantra or a small act of charity, which the traditions also accept.";

const VEDIC_SOURCES: [&str; 3] = [
    "Varahamihira — Brihat Samhita, chs. 80–83 on gems (tr. N. Chidambaram Iyer, 1884)",
    "Later Jyotish manuals and modern practice — the Navaratna pairing of gems with the grahas",
    "A Complete Book on Gems and Stones (Indian handbook; chapters on types of gems, Varahamihira, zodiac signs)",
];

const WESTERN_SOURCES: [&str; 5] = [
    "Flavius Josephus — Antiquities of the Jews III.7.7 (the breastplate stones as months or signs)",
    "Marbode of Rennes — De lapidibus (late 11th century)",
    "Heinrich Cornelius Agrippa — Three Books of Occult Philosophy I.23–29 (1533)",
    "George F. Kunz — The Curious Lore of Precious Stones (1913)",
    "National Association of Jewelers — birthstone list (Kansas City, 1912) and later revisions",
];

/// One of the nine Navaratna gems.
struct Graha {
    tail: &'static str,
    gem: &'static str,
    names: &'static str,
    graha: &'static str,
    body: &'static str,
    mineral: &'static str,
    substitutes: &'static str,
    setting: &'static str,
    lore: &'static str,
    use_note: &'static str,
}

const GRAHAS: [Graha; 9] = [
    Graha {
        tail: "ruby",
        gem: "Ruby",
        names: "Manikya (Sanskrit) · Manik (Hindi)",
        graha: "Surya (Sun)",
        body: "kb://bodies/sun",
        mineral: "Red corundum, coloured by chromium; the same mineral as sapphire",
        substitutes: "red garnet, red spinel, sunstone",
        setting: "gold; Sunday",
        lore: "Varahamihira's chapter on rubies says they come from three sources, which the translation gives as saugandhika, kuruvinda and crystal, each with its own colour and lustre. A good ruby is bright, glossy, clear, heavy, well shaped and so red that it tinges what is around it; a dull, lined, broken or gravelly one is faulty. The chapter prices rubies by weight and cuts the price sharply for every flaw. In a Navaratna setting the ruby sits in the centre, as the Sun does among the grahas.",
        use_note: "A ruby is considered for the Sun only when the Sun is a functional benefic for the ascendant, for example as lagna lord of Simha (Leo) or as lord of a trine. Heat treatment is routine, glass-filled rubies are common, and synthetic ruby has been made since 1902.",
    },
    Graha {
        tail: "pearl",
        gem: "Pearl",
        names: "Mukta (Sanskrit) · Moti (Hindi)",
        graha: "Chandra (Moon)",
        body: "kb://bodies/moon",
        mineral: "Organic: nacre (aragonite and conchiolin) grown by a mollusc",
        substitutes: "moonstone",
        setting: "silver; Monday",
        lore: "The Brihat Samhita names eight sources of pearls: elephants, serpents, oysters, fish, clouds, bamboo, whales and boars. Of these only the oyster is a real source; the rest belong to legend, and the text adds that those pearls are never bored and are beyond price. It lists the regions that produced pearls, from Ceylon and the Tamraparni river to Persia and the Himalaya, gives each colour to a deity, prices pearls and strings by weight, and names necklaces by their number of strands, including a string of 27 pearls called a nakshatra-mala.",
        use_note: "Pearl is considered for the Moon when the Moon is a functional benefic for the ascendant. Almost every pearl sold today is cultured; natural pearls are rare and costly, and dyed, coated and glass imitations are common.",
    },
    Graha {
        tail: "red-coral",
        gem: "Red coral",
        names: "Pravala (Sanskrit) · Moonga (Hindi)",
        graha: "Mangala (Mars)",
        body: "kb://bodies/mars",
        mineral: "Organic: the calcium-carbonate skeleton of precious coral (Corallium)",
        substitutes: "carnelian, red jasper",
        setting: "gold or copper; Tuesday",
        lore: "Varahamihira's notes on the lesser gems describe good coral as glossy, pure and red, and say it was believed to bring wealth and protect against poison. Coral is not a mineral but grows in the sea, which is why some Jyotish writers class it with pearl as an organic gem.",
        use_note: "Coral is considered for Mars when Mars rules good houses for the ascendant, as it does for Mesha (Aries), Vrischika (Scorpio), and for Karka (Cancer) and Simha (Leo), where Mars rules a trine. Harvesting of precious coral is regulated in many waters, and dyed bamboo coral, glass and plastic imitations are widely sold.",
    },
    Graha {
        tail: "emerald",
        gem: "Emerald",
        names: "Marakata (Sanskrit) · Panna (Hindi)",
        graha: "Budha (Mercury)",
        body: "kb://bodies/mercury",
        mineral: "Green beryl, coloured by chromium or vanadium",
        substitutes: "peridot, green tourmaline, jade",
        setting: "gold; Wednesday",
        lore: "The Brihat Samhita's chapter on emeralds is a single verse: an emerald the colour of a parrot, of bamboo leaves, of plantain bark or of the sirisha flower, of good quality, brings prosperity when worn at rites for the gods and the ancestors. The translator's note adds that emeralds are valued like rubies.",
        use_note: "Emerald is considered for Mercury when Mercury is a functional benefic, as lagna lord of Mithuna (Gemini) or Kanya (Virgo) or as lord of a trine. Nearly all emeralds are filled with oil or resin to hide fissures, and synthetic emerald has been on the market since the 1930s.",
    },
    Graha {
        tail: "yellow-sapphire",
        gem: "Yellow sapphire",
        names: "Pushparaga (Sanskrit) · Pukhraj (Hindi)",
        graha: "Guru (Jupiter)",
        body: "kb://bodies/jupiter",
        mineral: "Yellow corundum; in older usage pushparaga could also mean yellow topaz",
        substitutes: "yellow topaz, citrine",
        setting: "gold; Thursday",
        lore: "Pushparaga is one of the twenty-two gems Varahamihira lists, and Iyer's translation renders it as topaz. Later Jyotish practice settled on yellow sapphire, while the handbook in PARABOLA's sources still allows golden topaz in its place. The name means 'flower-coloured'.",
        use_note: "Yellow sapphire is considered for Jupiter when Jupiter is a functional benefic, as lagna lord of Dhanus (Sagittarius) or Meena (Pisces) or as lord of a trine. Heating and beryllium diffusion are common treatments, and yellow glass and synthetic corundum are cheap to make.",
    },
    Graha {
        tail: "diamond",
        gem: "Diamond",
        names: "Vajra (Sanskrit) · Heera (Hindi)",
        graha: "Shukra (Venus)",
        body: "kb://bodies/venus",
        mineral: "Crystalline carbon, the hardest natural mineral",
        substitutes: "white sapphire, white zircon, white topaz",
        setting: "silver or platinum; Friday",
        lore: "The Brihat Samhita opens its gem chapters with diamonds. It says a person's fortune depends on the gems they own and that gems should be examined by experts. It names the rivers and regions that yielded diamonds and their colours, gives each shape and colour of diamond to a deity (a white six-sided stone to Indra, for instance), and prices diamonds by weight in a table that falls steeply as the stone gets lighter. A superior diamond cannot be scratched by anything, is light and bright, and flashes like lightning or a rainbow; a flawed one is said to bring loss. The text also records that some authorities held diamonds should not be worn at all.",
        use_note: "Diamond is considered for Venus when Venus is a functional benefic, as lagna lord of Vrishabha (Taurus) or Tula (Libra) or as lord of a trine. Laboratory-grown diamonds and simulants such as cubic zirconia and moissanite are now common, and they are hard to tell apart without testing.",
    },
    Graha {
        tail: "blue-sapphire",
        gem: "Blue sapphire",
        names: "Nila or Indranila (Sanskrit) · Neelam (Hindi)",
        graha: "Shani (Saturn)",
        body: "kb://bodies/saturn",
        mineral: "Blue corundum, coloured by iron and titanium",
        substitutes: "amethyst, blue spinel, iolite",
        setting: "iron in some lists, silver or five-metal alloy in others; Saturday",
        lore: "Varahamihira lists sapphire and a deep-blue mahanila among his twenty-two gems, and the translator's note says sapphires are judged as rubies are, with a legend that a true mahanila turns milk blue. Among the Navaratna, blue sapphire has the strongest reputation: it is said to act quickly and powerfully, for good or ill.",
        use_note: "Because of that reputation, Jyotish writers advise more caution with blue sapphire than with any other stone. Many recommend it only when Saturn is a functional benefic, as yogakaraka for Vrishabha (Taurus) and Tula (Libra) ascendants or as lagna lord of Makara (Capricorn) and Kumbha (Aquarius), and many suggest a trial of a few days before wearing it for longer. Heat treatment is standard, and glass-filled and synthetic sapphire is common.",
    },
    Graha {
        tail: "hessonite",
        gem: "Hessonite",
        names: "Gomeda or Gomedaka (Sanskrit) · Gomed (Hindi)",
        graha: "Rahu (north lunar node)",
        body: "kb://bodies/lunar-nodes",
        mineral: "Hessonite, a honey-to-orange variety of grossular garnet",
        substitutes: "orange zircon, spessartite garnet",
        setting: "five-metal alloy (panchadhatu) or silver; Saturday",
        lore: "Gomedaka is one of Varahamihira's twenty-two gems. Its name is usually read as 'cow's fat', and the handbook compares its colour to honey or to red smoke. Rahu, a shadow planet rather than a body, has no lore in the older gem chapters; its stone comes from the later Navaratna scheme.",
        use_note: "Jyotish writers usually advise studying Rahu's sign, house, lord and dasha before considering its stone, because Rahu's results are hard to judge. Hessonite is inexpensive compared with the precious stones, but orange glass and other garnets are sold under its name.",
    },
    Graha {
        tail: "cats-eye",
        gem: "Cat's eye",
        names: "Vaidurya (Sanskrit) · Lehsunia (Hindi)",
        graha: "Ketu (south lunar node)",
        body: "kb://bodies/lunar-nodes",
        mineral: "Chrysoberyl with a sharp band of reflected light (chatoyancy)",
        substitutes: "tiger's eye and other chatoyant quartz",
        setting: "five-metal alloy or silver; no fixed weekday across manuals (often Tuesday or Thursday)",
        lore: "The Brihat Samhita's notes describe vaidurya as the colour of a peacock's tail, bamboo leaves or a kingfisher's wing, valued as sapphires are. The handbook calls the cat's eye sutra-mani, 'thread gem', after the line of light that moves across it. Scholars debate what older texts meant by vaidurya; the word is thought to be the source of the Greek and Latin 'beryl', so it may once have meant beryl rather than chrysoberyl.",
        use_note: "As with Rahu, Jyotish writers advise looking at Ketu's placement and dasha before considering its stone. Fine chrysoberyl cat's eye is costly; heated quartz, glass fibre-optic imitations and other chatoyant stones are often sold in its place.",
    },
];

/// Sign, Western stones (older lists), modern month stone borrowed for the sign,
/// that month, and a short note.
struct Sign {
    name: &'static str,
    slug: &'static str,
    traditional: &'static str,
    modern: &'static str,
    month: &'static str,
    rashi: &'static str,
    lord: &'static str,
    navaratna: &'static str,
    note: &'static str,
}

const SIGNS: [Sign; 12] = [
    Sign { name: "Aries", slug: "aries", traditional: "bloodstone; diamond or jasper in some lists", modern: "diamond", month: "April", rashi: "Mesha", lord: "Mars", navaratna: "red coral", note: "Bloodstone, a green chalcedony spotted with red, fits Aries through Mars, the planet of iron and blood; Agrippa puts bloodstone and haematite among the stones of Mars." },
    Sign { name: "Taurus", slug: "taurus", traditional: "sapphire; emerald in others", modern: "emerald", month: "May", rashi: "Vrishabha", lord: "Venus", navaratna: "diamond", note: "Emerald appears in both the older and the modern lists for Taurus, and its green suits Venus, to whom Agrippa gives emerald, beryl and green jasper." },
    Sign { name: "Gemini", slug: "gemini", traditional: "agate; chrysoprase in some lists", modern: "pearl, moonstone or alexandrite", month: "June", rashi: "Mithuna", lord: "Mercury", navaratna: "emerald", note: "Agate, banded and many-coloured, matches Mercury, whose stones Agrippa describes as 'of divers colours'." },
    Sign { name: "Cancer", slug: "cancer", traditional: "emerald; moonstone or pearl in others", modern: "ruby", month: "July", rashi: "Karka", lord: "the Moon", navaratna: "pearl", note: "The pearl and moonstone of the older lists follow the Moon, the sign's ruler; the modern ruby comes only from the July stone." },
    Sign { name: "Leo", slug: "leo", traditional: "onyx or sardonyx; ruby in some lists", modern: "peridot, spinel or sardonyx", month: "August", rashi: "Simha", lord: "the Sun", navaratna: "ruby", note: "Ruby for Leo follows the Sun, and in the Navaratna the Sun's ruby is the central stone." },
    Sign { name: "Virgo", slug: "virgo", traditional: "carnelian; jasper or sapphire in others", modern: "sapphire", month: "September", rashi: "Kanya", lord: "Mercury", navaratna: "emerald", note: "Virgo is the clearest case of the lists disagreeing: carnelian in the older tables, sapphire in the modern, emerald by its ruler." },
    Sign { name: "Libra", slug: "libra", traditional: "chrysolite (peridot); opal in some lists", modern: "opal or tourmaline", month: "October", rashi: "Tula", lord: "Venus", navaratna: "diamond", note: "Chrysolite, 'gold stone', was a name for several yellow-green stones, peridot among them; Agrippa lists it under Venus, the ruler of Libra." },
    Sign { name: "Scorpio", slug: "scorpio", traditional: "beryl or aquamarine; topaz in others", modern: "topaz or citrine", month: "November", rashi: "Vrischika", lord: "Mars", navaratna: "red coral", note: "Old 'topaz' was often a yellow or green stone that need not be the mineral called topaz today, so the Scorpio lists are especially hard to compare." },
    Sign { name: "Sagittarius", slug: "sagittarius", traditional: "topaz; turquoise in some lists", modern: "turquoise, zircon or tanzanite", month: "December", rashi: "Dhanus", lord: "Jupiter", navaratna: "yellow sapphire", note: "Yellow stones such as topaz go with Jupiter, the sign's ruler, which also has the yellow sapphire in the Navaratna." },
    Sign { name: "Capricorn", slug: "capricorn", traditional: "ruby; garnet or onyx in others", modern: "garnet", month: "January", rashi: "Makara", lord: "Saturn", navaratna: "blue sapphire", note: "Onyx, dark and heavy, is among the stones Agrippa gives to Saturn, the ruler of Capricorn." },
    Sign { name: "Aquarius", slug: "aquarius", traditional: "garnet; amethyst in some lists", modern: "amethyst", month: "February", rashi: "Kumbha", lord: "Saturn", navaratna: "blue sapphire", note: "Amethyst, from the Greek for 'not drunk', was worn against drunkenness in antiquity; it is the February stone of the modern lists." },
    Sign { name: "Pisces", slug: "pisces", traditional: "amethyst; aquamarine in others", modern: "aquamarine or bloodstone", month: "March", rashi: "Meena", lord: "Jupiter", navaratna: "yellow sapphire", note: "Aquamarine, 'sea water', suits a water sign, though its place in the modern lists comes from March, not from Pisces." },
];

/// The stones Agrippa (I.23–29) gives each classical planet, a fair summary of the
/// late-medieval lapidary tradition.
const PLANET_STONES: [(&str, &str, &str); 7] = [
    ("sun", "Sun", "carbuncle, chrysolite, hyacinth (jacinth), heliotrope and stones with a golden sparkle"),
    ("moon", "Moon", "selenite, crystal, pearls and white or pale green stones"),
    ("mercury", "Mercury", "emerald, agate, topaz and many-coloured stones"),
    ("venus", "Venus", "beryl, chrysolite, emerald, sapphire, green jasper, carnelian, lapis lazuli and coral"),
    ("mars", "Mars", "bloodstone and haematite, jasper, amethyst, diamond and lodestone; later lists add ruby and garnet for their red"),
    ("jupiter", "Jupiter", "hyacinth, beryl, sapphire, emerald and green jasper"),
    ("saturn", "Saturn", "onyx, sapphire, brown jasper, chalcedony, lodestone and dark, heavy stones"),
];

#[allow(clippy::too_many_arguments)]
fn base(
    tail: &str,
    title: String,
    subtitle: String,
    symbol: &str,
    body: String,
    reading: String,
    keywords: Vec<String>,
    related: Vec<String>,
    facts: Vec<(&str, String)>,
    sources: &[&str],
    lenses: &[&str],
) -> KnowledgeArticle {
    let slug = format!("{SLUG_PREFIX}{tail}");
    KnowledgeArticle {
        deep_link_uri: format!("parabola://v1/knowledge/{}", slug.trim_start_matches("kb://")),
        slug,
        category: "traditions".to_string(),
        title,
        subtitle,
        symbol: symbol.to_string(),
        astronomy: body,
        astrology: reading,
        preparation_notes: HONESTY.to_string(),
        keywords,
        related_slugs: related,
        preset_query_key: None,
        image_asset: None,
        nasa_id: None,
        nasa_credit: None,
        nasa_url: None,
        science_facts: facts
            .into_iter()
            .map(|(l, v)| ScienceFact { label: l.to_string(), value: v })
            .collect(),
        sources: sources.iter().map(|s| (*s).to_string()).collect(),
        traditions: lenses.iter().map(|s| (*s).to_string()).collect(),
        user_tags: Vec::new(),
        factoids: Vec::new(),
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
        expansion: None,
    }
}

fn western_overview() -> KnowledgeArticle {
    let table: Vec<String> = SIGNS
        .iter()
        .map(|s| format!("{} · older lists: {} · modern: {} ({} stone)", s.name, s.traditional, s.modern, s.month))
        .chain(std::iter::once("\nPlanetary stones (Agrippa, 1533):".to_string()))
        .chain(PLANET_STONES.iter().map(|(_, p, st)| format!("{p} · {st}")))
        .collect();
    base(
        "western",
        "Gemstones in Western astrology".to_string(),
        "Breastplate, lapidaries and the jewellers' lists: why the birthstones disagree".to_string(),
        "💎",
        format!(
            "The Western idea of a stone for each sign grew from several separate lists that were never one system.\n\nThe oldest is the breastplate of the high priest in Exodus 28: twelve stones in four rows, one for each tribe of Israel. In the first century CE Josephus wrote that the twelve stones could stand for the twelve months or for the twelve signs of the zodiac, but he gave no stone-by-sign table, and translators still disagree on which mineral each Hebrew name means. Revelation 21 adds a second list of twelve foundation stones.\n\nMedieval lapidaries such as Marbode of Rennes's De lapidibus (late eleventh century) describe the virtues of dozens of stones. Links between stones and planets reached Europe through Arabic and Hermetic works and are gathered in Agrippa's Three Books of Occult Philosophy (1533), which lists stones under each planet. Those lists overlap (sapphire appears under Saturn, Jupiter and Venus), and the old names did not always mean the mineral that carries the name now: 'sapphire' often meant lapis lazuli, 'hyacinth' an orange zircon or garnet, 'carbuncle' any glowing red stone, and 'chrysolite' or 'topaz' several yellow-green stones.\n\nWearing one stone for the month of birth is a later custom; George F. Kunz (1913) traced it to eighteenth-century Europe. In 1912 the (US) National Association of Jewelers fixed a list of stones by calendar month, revised in 1952 (sources differ on exactly what changed) and later (tanzanite was added for December in 2002 and spinel for August in 2016). That list is about months, not signs. Most 'modern' sign birthstones simply borrow the stone of the month in which most of the sign falls, which is why Aries gets April's diamond. Some astrological writers, such as Cornell (1933), give stones for the rising sign rather than the Sun sign.\n\n{}",
            table.join("\n")
        ),
        "In Western astrology a stone is a correspondence, like a colour, metal or plant: a way of expressing the nature of a sign or planet in matter. There is no single authoritative list, so PARABOLA shows the older lists and the modern list side by side and says where they disagree. The planetary stones of the lapidaries are the more traditional link, and through them a stone can be chosen for any planet in a chart, not only for the Sun's sign. Western stones belong to the tropical zodiac and are separate from the Navaratna of Jyotish, which follows the grahas and the sidereal ascendant.".to_string(),
        ["birthstones", "gemstones", "zodiac stones", "breastplate", "Josephus", "lapidary", "Marbode", "Agrippa", "planetary stones", "month stones", "1912 list"]
            .iter().map(|s| s.to_string()).collect(),
        std::iter::once(NAVARATNA_SLUG.to_string())
            .chain(SIGNS.iter().map(|s| format!("{SLUG_PREFIX}{}", s.slug)))
            .collect(),
        vec![
            ("Breastplate", "12 stones, Exodus 28".to_string()),
            ("Month list", "1912, revised 1952, 2002, 2016".to_string()),
            ("Planetary stones", "Agrippa I.23–29 (1533)".to_string()),
        ],
        &WESTERN_SOURCES,
        &WESTERN_LENSES,
    )
}

fn navaratna_overview() -> KnowledgeArticle {
    let table: Vec<String> = GRAHAS
        .iter()
        .map(|g| format!("{} · {} · {} · substitutes: {}", g.graha, g.gem, g.names, g.substitutes))
        .collect();
    base(
        "navaratna",
        "Navaratna: the nine gems of Jyotish".to_string(),
        "Ruby, pearl, coral, emerald, yellow sapphire, diamond, blue sapphire, hessonite, cat's eye".to_string(),
        "ॐ",
        format!(
            "{}\n\nThe classical Indian lore of gems is older than the link to the planets. Varahamihira's Brihat Samhita (sixth century) has a group of chapters on examining gems (ratna-pariksha): it lists twenty-two kinds, says a person's fortune follows the gems they own, names the regions that produced them, assigns colours and shapes to deities, prices diamonds, pearls and rubies by weight, and lists their faults. It judges gems by quality and does not assign them to the planets. The pairing of nine gems with the nine grahas comes from later Jyotish tradition and became the standard Navaratna. In jewellery the ruby, the Sun's stone, is set in the centre with the other eight around it.\n\nEach graha also has cheaper substitutes (upa-ratna), which differ from one author to the next. Many handbooks also name a metal and a weekday for each stone; the handbook in PARABOLA's sources gives gold for the Sun, Mars, Mercury and Jupiter, silver for the Moon and Venus, iron for Saturn and mixed metals for Rahu and Ketu.",
            table.join("\n")
        ),
        "Jyotish does not choose a gem by Sun sign. Gems are tied to grahas, and a graha's stone is considered only when that graha is a functional benefic for the person's ascendant (lagna) in the sidereal zodiac. Most writers start from the lagna lord and the lords of the fifth and ninth houses (the trines), avoid strengthening the lords of the sixth, eighth and twelfth houses, and weigh the running dasha. Signs are counted sidereally, about 24° behind the tropical zodiac at present, so a tropical Sun-sign list does not carry over. Blue sapphire carries the strongest warnings, and the stones of Rahu and Ketu are approached with care. Classical remedies in Parashari texts lean on mantra, worship and charity; gems became the best-known remedy mostly in modern practice, and traditional writers insist on natural, untreated, flawless stones, which is exactly what makes them expensive and easy to fake.".to_string(),
        ["Navaratna", "navratna", "ratna", "gems", "Jyotish gemstones", "upa-ratna", "upratna", "ratna pariksha", "Varahamihira", "Brihat Samhita", "lagna lord", "functional benefic", "graha", "remedies", "upaya"]
            .iter().map(|s| s.to_string()).collect(),
        std::iter::once(WESTERN_SLUG.to_string())
            .chain(GRAHAS.iter().map(|g| format!("{SLUG_PREFIX}{}", g.tail)))
            .collect(),
        vec![
            ("Gems", "9, one per graha".to_string()),
            ("Brihat Samhita", "22 kinds of gems, chs. 80–83".to_string()),
            ("Chosen by", "sidereal lagna and functional benefics, not Sun sign".to_string()),
        ],
        &VEDIC_SOURCES,
        &VEDIC_LENSES,
    )
}

fn graha_article(g: &Graha) -> KnowledgeArticle {
    base(
        g.tail,
        format!("{}: the gem of {}", g.gem, g.graha),
        format!("{} · Navaratna", g.names),
        "ॐ",
        format!("{}\n\nMineral: {}.\nSubstitutes (upa-ratna): {}.\nTraditional setting: {}.", g.lore, g.mineral, g.substitutes, g.setting),
        g.use_note.to_string(),
        vec![g.gem.to_string(), g.names.to_string(), g.graha.to_string(), "Navaratna".to_string(), "gemstone".to_string()],
        vec![NAVARATNA_SLUG.to_string(), g.body.to_string()],
        vec![
            ("Graha", g.graha.to_string()),
            ("Names", g.names.to_string()),
            ("Mineral", g.mineral.to_string()),
            ("Upa-ratna", g.substitutes.to_string()),
            ("Setting", g.setting.to_string()),
        ],
        &VEDIC_SOURCES,
        &VEDIC_LENSES,
    )
}

fn sign_article(s: &Sign) -> KnowledgeArticle {
    base(
        s.slug,
        format!("{}: stones in the Western lists", s.name),
        format!("Older lists: {} · modern list: {}", first(s.traditional), s.modern),
        "💎",
        format!(
            "Older lists: {}.\nModern list: {}, the {} stone of the jewellers' month list, used for {} because most of the sign falls in {}.\n\n{}",
            s.traditional, s.modern, s.month, s.name, s.month, s.note
        ),
        format!(
            "These lists belong to the tropical sign {} and disagree with one another; none is the original. Jyotish works differently: it gives no stone to a Sun sign, and when the sidereal rashi {} is the ascendant its lord {} points to {}, and only if the rest of the chart agrees.",
            s.name, s.rashi, s.lord, s.navaratna
        ),
        vec![s.name.to_string(), "birthstone".to_string(), "zodiac stone".to_string(), first(s.traditional).to_string(), s.modern.to_string()],
        vec![WESTERN_SLUG.to_string(), format!("kb://signs/{}", s.slug)],
        vec![
            ("Older lists", s.traditional.to_string()),
            ("Modern list", format!("{} ({})", s.modern, s.month)),
        ],
        &WESTERN_SOURCES,
        &WESTERN_LENSES,
    )
}

/// The first stone in a list such as "onyx or sardonyx; ruby in some lists".
fn first(list: &str) -> &str {
    list.split([';', ',']).next().unwrap_or(list).split(" or ").next().unwrap_or(list).trim()
}

fn build() -> Vec<KnowledgeArticle> {
    let mut out = vec![western_overview(), navaratna_overview()];
    out.extend(GRAHAS.iter().map(graha_article));
    out.extend(SIGNS.iter().map(sign_article));
    out
}

static ARTICLES: OnceLock<Vec<KnowledgeArticle>> = OnceLock::new();

/// All gemstone articles. They are ordinary built-ins, visible under the normal lenses.
pub fn articles() -> &'static [KnowledgeArticle] {
    ARTICLES.get_or_init(build)
}

pub fn get(slug: &str) -> Option<KnowledgeArticle> {
    articles().iter().find(|a| a.slug.eq_ignore_ascii_case(slug)).cloned()
}

fn factoid(tradition: &str, key: &str, term: String, text: String) -> TraditionFactoid {
    TraditionFactoid {
        id: format!("gem-{tradition}-{key}"),
        tradition: tradition.to_string(),
        term,
        text,
        tags: vec!["gemstones".to_string()],
        is_user_contributed: false,
        created_utc: None,
        updated_utc: None,
    }
}

/// Gemstone factoids for a built-in planet or sign article.
pub fn factoids_for(slug: &str) -> Vec<TraditionFactoid> {
    let s = slug.to_ascii_lowercase();
    let mut out = Vec::new();
    if let Some(body) = s.strip_prefix("kb://bodies/") {
        for g in GRAHAS.iter().filter(|g| g.body == s) {
            out.push(factoid(
                "vedic",
                g.tail,
                format!("Navaratna: {} ({})", g.gem, g.names),
                format!("The gem of {}. Jyotish considers it only when {} is a functional benefic for the sidereal ascendant; substitutes: {}.", g.graha, g.graha, g.substitutes),
            ));
        }
        if let Some((_, name, stones)) = PLANET_STONES.iter().find(|p| p.0 == body) {
            out.push(factoid(
                "medieval",
                body,
                format!("Lapidary stones of {name}"),
                format!("Agrippa (1533), following the medieval lapidaries, gives {name} {stones}. Old stone names do not always mean today's minerals."),
            ));
        }
    } else if let Some(sign) = s.strip_prefix("kb://signs/")
        && let Some(z) = SIGNS.iter().find(|z| z.slug == sign)
    {
        out.push(factoid(
            "medieval",
            z.slug,
            format!("Traditional stone: {}", first(z.traditional)),
            format!("Older Western lists give {} {}; the lists disagree, and none goes back to one source.", z.name, z.traditional),
        ));
        out.push(factoid(
            "modern",
            z.slug,
            format!("Modern birthstone: {}", z.modern),
            format!("The {} stone of the jewellers' month list (1912 and later revisions), borrowed for {} because most of the sign falls in {}.", z.month, z.name, z.month),
        ));
        out.push(factoid(
            "vedic",
            z.slug,
            format!("{} lagna: {}", z.rashi, z.navaratna),
            format!("When sidereal {} is the ascendant, its lord {} points to {}. Jyotish chooses gems by lagna and functional benefics, not by Sun sign.", z.rashi, z.lord, z.navaratna),
        ));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::knowledge::{get_knowledge_article_in_root, list_knowledge_articles_filtered_in_root};

    const BODIES: [&str; 8] = ["sun", "moon", "mars", "mercury", "jupiter", "venus", "saturn", "lunar-nodes"];

    #[test]
    fn every_graha_and_sign_is_covered_with_the_right_lens() {
        assert_eq!(articles().len(), 2 + 9 + 12);
        for g in &GRAHAS {
            let a = get(&format!("{SLUG_PREFIX}{}", g.tail)).unwrap();
            assert_eq!(a.traditions, vec!["vedic"], "{}", a.slug);
        }
        for s in &SIGNS {
            let a = get(&format!("{SLUG_PREFIX}{}", s.slug)).unwrap();
            assert_eq!(a.traditions, vec!["medieval", "modern"], "{}", a.slug);
        }
        assert_eq!(get(NAVARATNA_SLUG).unwrap().traditions, vec!["vedic"]);
        assert!(!get(WESTERN_SLUG).unwrap().traditions.contains(&"vedic".to_string()));
        for b in BODIES {
            assert!(GRAHAS.iter().any(|g| g.body == format!("kb://bodies/{b}")), "{b}");
        }
        assert_eq!(first("onyx or sardonyx; ruby in some lists"), "onyx");
    }

    #[test]
    fn factoids_reach_planet_and_sign_articles() {
        let tmp = std::env::temp_dir().join(format!("gem_kb_{}", std::process::id()));
        std::fs::create_dir_all(&tmp).unwrap();
        let mars = get_knowledge_article_in_root(&tmp, "kb://bodies/mars").unwrap();
        let has = |a: &KnowledgeArticle, trad: &str, needle: &str| {
            a.factoids.iter().any(|f| f.tradition == trad && f.text.to_lowercase().contains(needle))
        };
        assert!(mars.factoids.iter().any(|f| f.tradition == "vedic" && f.term.contains("Red coral")));
        assert!(has(&mars, "medieval", "bloodstone") && has(&mars, "medieval", "ruby"));
        let nodes = get_knowledge_article_in_root(&tmp, "kb://bodies/lunar-nodes").unwrap();
        assert_eq!(nodes.factoids.iter().filter(|f| f.id.starts_with("gem-vedic-")).count(), 2);
        for s in &SIGNS {
            let a = get_knowledge_article_in_root(&tmp, &format!("kb://signs/{}", s.slug)).unwrap();
            let gem: Vec<_> = a.factoids.iter().filter(|f| f.id.starts_with("gem-")).map(|f| f.tradition.as_str()).collect();
            assert_eq!(gem, ["medieval", "modern", "vedic"], "{}", s.slug);
        }
        for g in &GRAHAS {
            assert!(get_knowledge_article_in_root(&tmp, &format!("parabola://v1/knowledge/gemstones/{}", g.tail)).is_some());
        }

        // Western-only readers see Western stones; Jyotish readers see the Navaratna.
        let list = |lens: &str| -> Vec<String> {
            list_knowledge_articles_filtered_in_root(&tmp, None, None, Some(&[lens.to_string()]), None, true)
                .into_iter()
                .filter(|a| a.slug.starts_with(SLUG_PREFIX))
                .map(|a| a.slug)
                .collect()
        };
        let western = list("modern");
        let vedic = list("vedic");
        assert_eq!(western.len(), 13);
        assert_eq!(vedic.len(), 10);
        assert!(western.iter().all(|s| !vedic.contains(s)));
        assert!(list("hellenistic").is_empty());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn spanish_pack_covers_every_article_and_factoid() {
        let es: serde_json::Value =
            serde_json::from_str(include_str!("../../../flutter_ui/assets/l10n/kb_es.json")).unwrap();
        for a in articles() {
            assert!(es["articles"][&a.slug]["title"].is_string(), "{}", a.slug);
        }
        let slugs = BODIES.iter().map(|b| format!("kb://bodies/{b}")).chain(SIGNS.iter().map(|s| format!("kb://signs/{}", s.slug)));
        for slug in slugs {
            for f in factoids_for(&slug) {
                assert!(es["factoids"][&f.id]["text"].is_string(), "{}", f.id);
            }
        }
        let mut mars = crate::knowledge::get_knowledge_article("kb://bodies/mars").unwrap();
        crate::knowledge_i18n::localize_knowledge_article(&mut mars, "es");
        assert!(mars.factoids.iter().any(|f| f.term.starts_with("Navaratna: Coral rojo")));
        let mut ruby = get("kb://gemstones/ruby").unwrap();
        crate::knowledge_i18n::localize_knowledge_article(&mut ruby, "es");
        assert_eq!(ruby.title, "Rubí: la gema de Surya (Sol)");
    }
}
