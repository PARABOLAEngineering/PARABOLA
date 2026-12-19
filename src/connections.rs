//! Connections: the features that help people find each other.
//!
//! - [`read_compatibility`] turns a synastry comparison into a plain-language,
//!   speakable reading ("the arc of your lives, together").
//! - [`add_person_from_text`] saves a chart from spoken or typed birth details.
//! - [`save_moment`] names and saves the chart of this moment, here.
//! - [`save_moment_from_text`] does the same for a moment named in free text.
//! - [`find_case`] turns a spoken name into a saved chart to open.
//!
//! All back intents, so voice assistants, scripts and the UI share them.

use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::cases::{CaseChartInput, CaseChartRecord, InvestigationCase};
use crate::sparse::{ChartComparison, SparseChartQuery};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompatibilityReading {
    pub name_a: String,
    pub name_b: String,
    /// 0..=100.
    pub score: u8,
    pub verdict: String,
    /// What draws and holds them together, strongest first.
    pub strengths: Vec<String>,
    /// What they will need to work on, strongest first.
    pub challenges: Vec<String>,
    /// Caveats, such as a missing birth time.
    pub notes: Vec<String>,
    /// The whole reading as a few sentences to read aloud.
    pub spoken: String,
    /// Vedic Ashtakoota (guna milan) on the sidereal Moons, out of 36.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ashtakoota: Option<crate::vedic::nakshatra_adv::AshtakootaReport>,
    /// Language the text is in ("en", "hi", "ta").
    #[serde(default)]
    pub lang: String,
}

fn importance(body: &str) -> f64 {
    match body {
        "Sun" | "Moon" | "Venus" => 3.0,
        "Mars" => 2.5,
        "Mercury" | "Jupiter" | "Saturn" => 1.5,
        "Ascendant" | "ASC" => 2.5,
        "Uranus" | "Neptune" | "Pluto" => 0.8,
        _ => 0.6,
    }
}

fn is_hard_body(body: &str) -> bool {
    matches!(body, "Mars" | "Saturn" | "Uranus" | "Neptune" | "Pluto")
}

/// Plain words for the pair, in harmony or under tension.
fn pair_meaning(a: &str, b: &str, harmonious: bool) -> Option<&'static str> {
    let (x, y) = if a <= b { (a, b) } else { (b, a) };
    Some(match ((x, y), harmonious) {
        (("Moon", "Sun"), true) => "you understand each other at a gut level",
        (("Moon", "Sun"), false) => "what one needs and what the other wants can pull apart",
        (("Moon", "Moon"), true) => "you feel at home with each other",
        (("Moon", "Moon"), false) => "your moods run on different rhythms",
        (("Mars", "Venus"), true) => "strong romantic and physical chemistry",
        (("Mars", "Venus"), false) => "hot attraction that can spark friction",
        (("Sun", "Venus"), true) => "real affection and admiration",
        (("Sun", "Venus"), false) => "affection, with different ideas of how to show it",
        (("Moon", "Venus"), true) => "tenderness comes easily",
        (("Moon", "Venus"), false) => "love is there, but feelings can get hurt",
        (("Venus", "Venus"), true) => "you love the same things",
        (("Venus", "Venus"), false) => "your tastes differ",
        (("Mars", "Mars"), true) => "you energise each other",
        (("Mars", "Mars"), false) => "you can clash over who leads",
        (("Sun", "Sun"), true) => "kindred spirits",
        (("Sun", "Sun"), false) => "two strong wills",
        (("Mars", "Moon"), true) => "protective, passionate care",
        (("Mars", "Moon"), false) => "quick tempers meet tender feelings",
        (("Mars", "Sun"), true) => "you spur each other on",
        (("Mars", "Sun"), false) => "competition can creep in",
        (("Mercury", "Mercury"), true) | (("Mercury", "Sun"), true) | (("Mercury", "Moon"), true) => {
            "conversation flows"
        }
        (("Mercury", "Mercury"), false) | (("Mercury", "Sun"), false) | (("Mercury", "Moon"), false) => {
            "you can talk past each other"
        }
        (("Jupiter", _), true) | ((_, "Jupiter"), true) => "generosity and good luck together",
        (("Jupiter", _), false) | ((_, "Jupiter"), false) => "you can bring out each other's excesses",
        (("Saturn", _), true) | ((_, "Saturn"), true) => "staying power: this bond is built to last",
        (("Saturn", _), false) | ((_, "Saturn"), false) => "duty and distance can weigh on the bond",
        _ => return None,
    })
}

fn possessive(name: &str) -> String {
    if name.eq_ignore_ascii_case("you") {
        "your".to_string()
    } else if name.ends_with('s') {
        format!("{name}'")
    } else {
        format!("{name}'s")
    }
}

fn aspect_verb(aspect: &str) -> &'static str {
    match aspect {
        "Conjunction" => "joins",
        "Opposition" => "faces",
        "Trine" => "harmonises with",
        "Square" => "challenges",
        "Sextile" => "supports",
        _ => "meets",
    }
}

/// Reads a comparison of A's chart with B's as a compatibility verdict.
pub fn read_compatibility(cmp: &ChartComparison, name_a: &str, name_b: &str) -> CompatibilityReading {
    read_compatibility_in(cmp, name_a, name_b, "en")
}

/// [`read_compatibility`] in `lang`: Hindi and Tamil get the whole reading in
/// their language, led by the guna milan score; other languages get English.
pub fn read_compatibility_in(
    cmp: &ChartComparison,
    name_a: &str,
    name_b: &str,
    lang: &str,
) -> CompatibilityReading {
    let l = Lang::from_code(lang);
    let mut sum = 0.0;
    let mut strengths: Vec<(f64, String)> = Vec::new();
    let mut challenges: Vec<(f64, String)> = Vec::new();

    for asp in &cmp.cross_aspects {
        let (a, b) = (asp.body_a.as_str(), asp.body_b.as_str());
        let max_orb = match asp.aspect_name.as_str() {
            "Conjunction" | "Opposition" => 8.0,
            "Trine" | "Square" => 6.0,
            "Sextile" => 4.0,
            _ => 3.0,
        };
        let tightness = (1.0 - 0.6 * asp.orb_deg / max_orb).clamp(0.2, 1.0);
        let certainty = if asp.certain { 1.0 } else { 0.5 };
        let pair = importance(a) * importance(b) / 9.0;
        let lovers = matches!((a, b), ("Venus", "Mars") | ("Mars", "Venus"));
        let valence = match asp.aspect_name.as_str() {
            "Trine" => 1.0,
            "Sextile" => 0.8,
            "Conjunction" if lovers => 1.0,
            "Conjunction" if a == "Saturn" || b == "Saturn" => 0.3,
            "Conjunction" if is_hard_body(a) || is_hard_body(b) => -0.2,
            "Conjunction" => 0.9,
            // Oppositions attract as much as they strain.
            "Opposition" if lovers => 0.4,
            "Opposition" => -0.3,
            "Square" => -0.7,
            _ => -0.3,
        };
        let w = valence * pair * tightness * certainty;
        sum += w;
        let harmonious = valence > 0.0;
        if let Some(meaning) = pair_meaning(a, b, harmonious) {
            let line = l.aspect_line(name_a, a, &asp.aspect_name, name_b, b, meaning);
            if harmonious {
                strengths.push((w, line));
            } else {
                challenges.push((-w, line));
            }
        }
    }

    // Lights and lovers falling in each other's houses of romance (5) and
    // partnership (7).
    for ov in cmp.b_in_a_houses.iter().chain(cmp.a_in_b_houses.iter()) {
        if !matches!(ov.body_name.as_str(), "Sun" | "Moon" | "Venus" | "Mars" | "Jupiter") {
            continue;
        }
        let (guest, host) = if ov.owner == "A" { (name_b, name_a) } else { (name_a, name_b) };
        if !matches!(ov.house, 5 | 7) {
            continue;
        }
        let w = 0.5 * importance(&ov.body_name) / 3.0;
        sum += w;
        strengths.push((w, l.house_line(guest, &ov.body_name, host, ov.house)));
    }

    let score = (50.0 + 50.0 * (sum / 5.0).tanh()).round().clamp(1.0, 99.0) as u8;
    let verdict = match score {
        80.. => "a rare, natural match",
        65..=79 => "a warm, promising match",
        50..=64 => "a real connection, with things to work on",
        35..=49 => "a challenging match that can grow you both",
        _ => "a tough match that asks real effort of you both",
    }
    ;
    let verdict = l.tr(verdict);

    strengths.sort_by(|x, y| y.0.total_cmp(&x.0));
    challenges.sort_by(|x, y| y.0.total_cmp(&x.0));
    let strengths: Vec<String> = strengths.into_iter().map(|(_, s)| s).take(5).collect();
    let challenges: Vec<String> = challenges.into_iter().map(|(_, s)| s).take(3).collect();

    let mut notes = Vec::new();
    for (chart, name) in [(&cmp.chart_a, name_a), (&cmp.chart_b, name_b)] {
        if !chart.has_houses {
            notes.push(l.no_time_note(name));
        }
    }

    let ashtakoota = sidereal_moon(&cmp.chart_a)
        .zip(sidereal_moon(&cmp.chart_b))
        .map(|(a, b)| crate::vedic::nakshatra_adv::compute_ashtakoota(a, b));
    let spoken = l.spoken(name_a, name_b, score, &verdict, &strengths, &challenges, &notes, ashtakoota.as_ref());

    CompatibilityReading {
        name_a: name_a.to_string(),
        name_b: name_b.to_string(),
        score,
        verdict,
        strengths,
        challenges,
        notes,
        spoken,
        ashtakoota,
        lang: l.code().to_string(),
    }
}

/// The Moon's sidereal (Lahiri) longitude, for guna milan.
fn sidereal_moon(chart: &crate::sparse::SparseChartAnalysis) -> Option<f64> {
    let moon = chart.planets.iter().find(|p| p.name == "Moon")?;
    let lon = if chart.zodiac_mode.starts_with("Sidereal") {
        moon.lon
    } else {
        moon.lon - crate::dasha::lahiri_ayanamsa_deg_for_jd(chart.jd_ut)
    };
    Some(lon.rem_euclid(360.0))
}

#[derive(Clone, Copy, PartialEq)]
enum Lang {
    En,
    Hi,
    Ta,
}

impl Lang {
    fn from_code(code: &str) -> Self {
        match crate::ui_theme::normalize_language_code(code).as_str() {
            "hi" => Lang::Hi,
            "ta" => Lang::Ta,
            _ => Lang::En,
        }
    }

    fn code(self) -> &'static str {
        match self {
            Lang::En => "en",
            Lang::Hi => "hi",
            Lang::Ta => "ta",
        }
    }

    /// An English phrase in this language; English if untranslated.
    fn tr(self, en: &str) -> String {
        let row = PHRASES.iter().find(|r| r.0 == en);
        match (self, row) {
            (Lang::Hi, Some(r)) => r.1.to_string(),
            (Lang::Ta, Some(r)) => r.2.to_string(),
            _ => en.to_string(),
        }
    }

    fn name(self, name: &str) -> String {
        match (self, is_me(name) || name == "You") {
            (Lang::Hi, true) => "आप".into(),
            (Lang::Ta, true) => "நீங்கள்".into(),
            _ => name.to_string(),
        }
    }

    fn planet(self, p: &str) -> String {
        let i = ["Sun", "Moon", "Mercury", "Venus", "Mars", "Jupiter", "Saturn", "Uranus", "Neptune", "Pluto"]
            .iter()
            .position(|x| *x == p);
        match (self, i) {
            (Lang::Hi, Some(i)) => ["सूर्य", "चंद्रमा", "बुध", "शुक्र", "मंगल", "गुरु", "शनि", "अरुण", "वरुण", "यम"][i].into(),
            (Lang::Ta, Some(i)) => {
                ["சூரியன்", "சந்திரன்", "புதன்", "சுக்கிரன்", "செவ்வாய்", "குரு", "சனி", "யுரேனஸ்", "நெப்டியூன்", "புளூட்டோ"][i].into()
            }
            _ => p.to_string(),
        }
    }

    /// "Ana's" / "अना का" / "அனா அவர்களின்"; "your" / "आपका" / "உங்கள்".
    fn of(self, name: &str) -> String {
        let me = is_me(name) || name == "You";
        match self {
            Lang::En => possessive(name),
            Lang::Hi if me => "आपका".into(),
            Lang::Hi => format!("{name} का"),
            Lang::Ta if me => "உங்கள்".into(),
            Lang::Ta => format!("{name} அவர்களின்"),
        }
    }

    fn aspect(self, aspect: &str) -> String {
        match self {
            Lang::En => aspect_verb(aspect).to_string(),
            Lang::Hi => match aspect {
                "Conjunction" => "युति",
                "Opposition" => "प्रतियुति",
                "Trine" => "त्रिकोण",
                "Square" => "केंद्र (चतुष्कोण)",
                "Sextile" => "षट्कोण",
                _ => "संबंध",
            }
            .into(),
            Lang::Ta => match aspect {
                "Conjunction" => "சேர்க்கை",
                "Opposition" => "எதிர்நிலை",
                "Trine" => "திரிகோணம்",
                "Square" => "சதுரம்",
                "Sextile" => "அறுகோணம்",
                _ => "தொடர்பு",
            }
            .into(),
        }
    }

    fn aspect_line(self, a: &str, pa: &str, aspect: &str, b: &str, pb: &str, meaning: &str) -> String {
        match self {
            Lang::En => capitalise(&format!("{} {pa} {} {} {pb}: {meaning}", self.of(a), self.aspect(aspect), self.of(b))),
            _ => format!(
                "{} {} – {} {}, {}: {}",
                self.of(a),
                self.planet(pa),
                self.of(b),
                self.planet(pb),
                self.aspect(aspect),
                self.tr(meaning)
            ),
        }
    }

    fn house_line(self, guest: &str, body: &str, host: &str, house: u8) -> String {
        match (self, house) {
            (Lang::En, 7) => capitalise(&format!("{} {body} falls in {} house of partnership", self.of(guest), self.of(host))),
            (Lang::En, _) => capitalise(&format!("{} {body} falls in {} house of romance", self.of(guest), self.of(host))),
            (Lang::Hi, 7) => format!("{} {} {} सप्तम भाव (साझेदारी) में है", self.of(guest), self.planet(body), self.of(host).replace(" का", " के").replace("आपका", "आपके")),
            (Lang::Hi, _) => format!("{} {} {} पंचम भाव (प्रेम) में है", self.of(guest), self.planet(body), self.of(host).replace(" का", " के").replace("आपका", "आपके")),
            (Lang::Ta, 7) => format!("{} {}, {} 7-ஆம் பாவத்தில் (கூட்டுறவு) உள்ளது", self.of(guest), self.planet(body), self.of(host)),
            (Lang::Ta, _) => format!("{} {}, {} 5-ஆம் பாவத்தில் (காதல்) உள்ளது", self.of(guest), self.planet(body), self.of(host)),
        }
    }

    fn no_time_note(self, name: &str) -> String {
        match self {
            Lang::En => format!("Without {} birth time and place, the Moon and houses are approximate.", possessive(name)),
            Lang::Hi => format!("{} जन्म-समय और स्थान न होने से चंद्रमा और भाव अनुमानित हैं।", self.of(name)),
            Lang::Ta => format!("{} பிறந்த நேரமும் இடமும் இல்லாததால், சந்திரனும் பாவங்களும் தோராயமானவை.", self.of(name)),
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn spoken(
        self,
        a: &str,
        b: &str,
        score: u8,
        verdict: &str,
        strengths: &[String],
        challenges: &[String],
        notes: &[String],
        guna: Option<&crate::vedic::nakshatra_adv::AshtakootaReport>,
    ) -> String {
        let (a, b) = (self.name(a), self.name(b));
        let nadi = guna.is_some_and(|g| g.nadi_dosha && !g.nadi_cancelled);
        let mut out = match (self, guna) {
            (Lang::Hi, Some(g)) => format!(
                "{a} और {b}: अष्टकूट गुण मिलान में 36 में से {} गुण{}। कुल अनुकूलता 100 में से {score}, {verdict}।",
                fmt_points(g.total_points),
                if nadi { ", नाड़ी दोष के साथ" } else { "" }
            ),
            (Lang::Ta, Some(g)) => format!(
                "{a} மற்றும் {b}: அஷ்டகூட பொருத்தத்தில் 36-க்கு {} புள்ளிகள்{}. மொத்தப் பொருத்தம் 100-க்கு {score}, {verdict}.",
                fmt_points(g.total_points),
                if nadi { ", நாடி தோஷத்துடன்" } else { "" }
            ),
            (Lang::Hi, None) => format!("{a} और {b}: 100 में से {score}, {verdict}।"),
            (Lang::Ta, None) => format!("{a} மற்றும் {b}: 100-க்கு {score}, {verdict}."),
            (Lang::En, _) => format!("{a} and {b}: {score} out of 100, {verdict}."),
        };
        let (strongest, also, watch, stop) = match self {
            Lang::En => ("Strongest", "Also", "Watch for", "."),
            Lang::Hi => ("सबसे मज़बूत", "साथ ही", "ध्यान रखें", "।"),
            Lang::Ta => ("மிக வலுவானது", "மேலும்", "கவனிக்க", "."),
        };
        let soft = |s: &str| if self == Lang::En { lower_first(s) } else { s.to_string() };
        if let Some(s) = strengths.first() {
            out.push_str(&format!(" {strongest}: {s}{stop}"));
        }
        if let Some(s) = strengths.get(1) {
            out.push_str(&format!(" {also}, {}{stop}", soft(s)));
        }
        if let Some(c) = challenges.first() {
            out.push_str(&format!(" {watch}: {}{stop}", soft(c)));
        }
        if let Some(n) = notes.first() {
            out.push(' ');
            out.push_str(n);
        }
        out
    }
}

fn fmt_points(p: f64) -> String {
    if p.fract().abs() < 0.01 { format!("{p:.0}") } else { format!("{p:.1}") }
}

/// (English, Hindi, Tamil). Machine-drafted; a native-speaker review is due.
const PHRASES: &[(&str, &str, &str)] = &[
    ("you understand each other at a gut level", "आप एक-दूसरे को भीतर से समझते हैं", "நீங்கள் ஒருவரையொருவர் உள்ளுணர்வால் புரிந்துகொள்கிறீர்கள்"),
    ("what one needs and what the other wants can pull apart", "एक की ज़रूरत और दूसरे की चाह अलग दिशाओं में खिंच सकती हैं", "ஒருவரின் தேவையும் மற்றவரின் விருப்பமும் வேறு திசைகளில் இழுக்கலாம்"),
    ("you feel at home with each other", "आप एक-दूसरे के साथ घर जैसा महसूस करते हैं", "ஒருவருடன் ஒருவர் வீட்டில் இருப்பது போல் உணர்கிறீர்கள்"),
    ("your moods run on different rhythms", "आपके मन की लय अलग-अलग है", "உங்கள் மனநிலைகள் வெவ்வேறு தாளத்தில் ஓடுகின்றன"),
    ("strong romantic and physical chemistry", "गहरा प्रेम और शारीरिक आकर्षण", "வலுவான காதலும் உடல் ஈர்ப்பும்"),
    ("hot attraction that can spark friction", "तीव्र आकर्षण, जो टकराव भी ला सकता है", "உரசலையும் உண்டாக்கக்கூடிய தீவிர ஈர்ப்பு"),
    ("real affection and admiration", "सच्चा स्नेह और सम्मान", "உண்மையான பாசமும் மதிப்பும்"),
    ("affection, with different ideas of how to show it", "स्नेह है, पर उसे जताने के ढंग अलग हैं", "பாசம் உண்டு, ஆனால் அதைக் காட்டும் விதம் வேறுபடும்"),
    ("tenderness comes easily", "कोमलता सहज रूप से आती है", "கனிவு இயல்பாக வருகிறது"),
    ("love is there, but feelings can get hurt", "प्रेम है, पर भावनाएँ आहत हो सकती हैं", "அன்பு உண்டு, ஆனால் மனம் புண்படலாம்"),
    ("you love the same things", "आपको एक जैसी चीज़ें प्रिय हैं", "உங்களுக்கு ஒரே விஷயங்கள் பிடிக்கும்"),
    ("your tastes differ", "आपकी रुचियाँ अलग हैं", "உங்கள் ரசனைகள் வேறுபடுகின்றன"),
    ("you energise each other", "आप एक-दूसरे में ऊर्जा भरते हैं", "நீங்கள் ஒருவருக்கொருவர் உற்சாகம் தருகிறீர்கள்"),
    ("you can clash over who leads", "कौन आगे चले, इस पर टकराव हो सकता है", "யார் வழிநடத்துவது என்பதில் மோதல் வரலாம்"),
    ("kindred spirits", "एक जैसी आत्माएँ", "ஒத்த மனம் கொண்டவர்கள்"),
    ("two strong wills", "दो दृढ़ इच्छाशक्तियाँ", "இரண்டு உறுதியான மனங்கள்"),
    ("protective, passionate care", "रक्षा करने वाली, जोशीली परवाह", "பாதுகாக்கும், தீவிரமான அக்கறை"),
    ("quick tempers meet tender feelings", "जल्दी भड़कने वाला स्वभाव कोमल भावनाओं से मिलता है", "விரைவான கோபம் மென்மையான உணர்வுகளைச் சந்திக்கிறது"),
    ("you spur each other on", "आप एक-दूसरे को आगे बढ़ाते हैं", "நீங்கள் ஒருவரையொருவர் முன்னேறத் தூண்டுகிறீர்கள்"),
    ("competition can creep in", "होड़ घर कर सकती है", "போட்டி மனப்பான்மை நுழையலாம்"),
    ("conversation flows", "बातचीत सहज बहती है", "உரையாடல் இயல்பாகப் பாய்கிறது"),
    ("you can talk past each other", "आप एक-दूसरे की बात चूक सकते हैं", "ஒருவர் சொல்வதை மற்றவர் தவறாகப் புரிந்துகொள்ளலாம்"),
    ("generosity and good luck together", "साथ में उदारता और सौभाग्य", "சேர்ந்து தாராள மனமும் நல்ல அதிர்ஷ்டமும்"),
    ("you can bring out each other's excesses", "आप एक-दूसरे की अति को बढ़ा सकते हैं", "ஒருவரின் அளவுமீறலை மற்றவர் தூண்டலாம்"),
    ("staying power: this bond is built to last", "टिकाऊपन: यह बंधन लंबा चलने के लिए बना है", "நிலைத்தன்மை: இந்த உறவு நீடிக்கக் கட்டப்பட்டது"),
    ("duty and distance can weigh on the bond", "कर्तव्य और दूरी इस बंधन पर भारी पड़ सकते हैं", "கடமையும் இடைவெளியும் இந்த உறவைப் பாரமாக்கலாம்"),
    ("a rare, natural match", "दुर्लभ, स्वाभाविक जोड़ी", "அரிய, இயல்பான பொருத்தம்"),
    ("a warm, promising match", "स्नेह भरी, आशाजनक जोड़ी", "அன்பான, நம்பிக்கையூட்டும் பொருத்தம்"),
    ("a real connection, with things to work on", "सच्चा जुड़ाव, कुछ बातों पर काम ज़रूरी", "உண்மையான பிணைப்பு, சில விஷயங்களில் உழைப்பு தேவை"),
    ("a challenging match that can grow you both", "चुनौती भरी जोड़ी, जो दोनों को निखार सकती है", "சவாலான பொருத்தம், இருவரையும் வளர்க்கக்கூடியது"),
    ("a tough match that asks real effort of you both", "कठिन जोड़ी, जिसमें दोनों को सच्ची मेहनत करनी होगी", "கடினமான பொருத்தம், இருவரின் உண்மையான முயற்சி தேவை"),
];

fn capitalise(s: &str) -> String {
    let mut c = s.chars();
    match c.next() {
        Some(f) => f.to_uppercase().collect::<String>() + c.as_str(),
        None => String::new(),
    }
}

fn lower_first(s: &str) -> String {
    // Keep names capitalised: only lower "Your".
    s.strip_prefix("Your ").map(|r| format!("your {r}")).unwrap_or_else(|| s.to_string())
}

/// The chart that a saved record was cast from, as a comparison query.
pub fn query_from_record(r: &CaseChartRecord) -> SparseChartQuery {
    SparseChartQuery {
        zodiac_mode: r.zodiac_mode.clone(),
        year: r.year,
        month: r.month,
        day: r.day,
        time_type: r.time_type.clone(),
        time_str: r.time_str.clone(),
        location_name: r.location_name.clone(),
        lat: r.lat,
        lon: r.lon,
        timezone: r.timezone.clone(),
        hsys: r.hsys.clone(),
        sidereal_ayanamsa: r.sidereal_ayanamsa,
        body_ids: vec![],
        sidereal_config: r.sidereal_config.clone(),
    }
}

fn is_me(name: &str) -> bool {
    matches!(
        name.trim().to_ascii_lowercase().as_str(),
        "" | "me" | "myself" | "i" | "you" | "self" | "mine" | "my chart"
    )
}

/// The user's own chart: the profile's linked chart, else any chart marked
/// as "self".
pub fn find_self_chart(
    cases_root: &Path,
    profile_link: Option<(&str, &str)>,
) -> Option<(InvestigationCase, CaseChartRecord)> {
    if let Some((case_id, chart_id)) = profile_link
        && let Some(case) = crate::cases::get_case_in_dir(cases_root, case_id)
        && let Some(ch) = case.charts.iter().find(|c| c.id == chart_id).cloned()
    {
        return Some((case, ch));
    }
    for summary in crate::cases::list_cases_in_dir(cases_root) {
        if let Some(case) = crate::cases::get_case_in_dir(cases_root, &summary.id)
            && let Some(ch) = case
                .charts
                .iter()
                .find(|c| c.subject_designation.eq_ignore_ascii_case("self"))
                .cloned()
        {
            return Some((case, ch));
        }
    }
    None
}

fn primary_chart(case: &InvestigationCase) -> Option<CaseChartRecord> {
    case.primary_chart_id
        .as_deref()
        .and_then(|id| case.charts.iter().find(|c| c.id == id))
        .or_else(|| case.charts.iter().find(|c| c.role == "natal"))
        .or_else(|| case.charts.first())
        .cloned()
}

/// A saved case by case id, title, or chart label, as the user would say it.
/// Exact matches win, then a prefix ("Noah" for "Noah Kahan"), then any title
/// that contains the words.
pub fn find_case(cases_root: &Path, query: &str) -> Option<InvestigationCase> {
    let want = query.trim().to_lowercase();
    if want.is_empty() {
        return None;
    }
    let load = |id: &str| crate::cases::get_case_in_dir(cases_root, id);
    if let Some(case) = load(query.trim()) {
        return Some(case);
    }
    let summaries = crate::cases::list_cases_in_dir(cases_root);
    let mut prefix_hit: Option<&str> = None;
    let mut contains_hit: Option<&str> = None;
    for s in &summaries {
        let title = s.title.trim().to_lowercase();
        if title == want {
            return load(&s.id);
        }
        if s.primary_chart
            .as_ref()
            .map(|c| c.label.trim().to_lowercase())
            .is_some_and(|label| label == want)
        {
            return load(&s.id);
        }
        if title.starts_with(&format!("{want} ")) || title.starts_with(&format!("{want} —")) {
            prefix_hit.get_or_insert(&s.id);
        } else if title.contains(&want) {
            contains_hit.get_or_insert(&s.id);
        }
    }
    prefix_hit.or(contains_hit).and_then(load)
}

/// A saved person by case id, case title or chart label (exact match first,
/// then a prefix such as a first name).
pub fn find_person(cases_root: &Path, who: &str) -> Option<(InvestigationCase, CaseChartRecord)> {
    let want = who.trim().to_lowercase();
    if want.is_empty() {
        return None;
    }
    let summaries = crate::cases::list_cases_in_dir(cases_root);
    let load = |id: &str| crate::cases::get_case_in_dir(cases_root, id);
    if let Some(case) = load(who.trim())
        && let Some(ch) = primary_chart(&case)
    {
        return Some((case, ch));
    }
    let mut prefix_hit = None;
    for s in &summaries {
        let title = s.title.trim().to_lowercase();
        if title == want {
            let case = load(&s.id)?;
            let ch = primary_chart(&case)?;
            return Some((case, ch));
        }
        if prefix_hit.is_none() && title.starts_with(&format!("{want} ")) {
            prefix_hit = Some(s.id.clone());
        }
    }
    let case = load(&prefix_hit?)?;
    let ch = primary_chart(&case)?;
    Some((case, ch))
}

/// Compatibility between two people named as the user would say them:
/// "me" (or nothing) means the user's own chart.
pub fn compatibility_between(
    cases_root: &Path,
    profile_link: Option<(&str, &str)>,
    person_a: Option<&str>,
    person_b: &str,
) -> Result<CompatibilityReading, String> {
    let lang = crate::knowledge_i18n::resolve_effective_kb_lang(None);
    let l = Lang::from_code(&lang);
    let resolve = |who: Option<&str>| -> Result<(String, CaseChartRecord), String> {
        match who {
            Some(w) if !is_me(w) => find_person(cases_root, w)
                .map(|(case, ch)| (case.title, ch))
                .ok_or_else(|| match l {
                    Lang::Hi => format!("PARABOLA में {w} नहीं मिले। पहले उनका जन्म विवरण जोड़ें।"),
                    Lang::Ta => format!("PARABOLA-வில் {w} கிடைக்கவில்லை. முதலில் அவர்களின் பிறப்பு விவரங்களைச் சேர்க்கவும்."),
                    Lang::En => format!("I couldn't find {w} in PARABOLA. Add their birth details first."),
                }),
            _ => find_self_chart(cases_root, profile_link)
                .map(|(_, ch)| ("You".to_string(), ch))
                .ok_or_else(|| match l {
                    Lang::Hi => "मुझे अभी आपका जन्म विवरण नहीं पता। पहले स्वयं को जोड़ें, जैसे: मुझे PARABOLA में जोड़ो, जन्म 3 मार्च 1990, शाम 7:30, वाराणसी।".to_string(),
                    Lang::Ta => "உங்கள் பிறப்பு விவரங்கள் இன்னும் தெரியவில்லை. முதலில் உங்களைச் சேர்க்கவும், உதாரணமாக: என்னை PARABOLA-வில் சேர், பிறந்தது 3 மார்ச் 1990, மாலை 7:30, மதுரை.".to_string(),
                    Lang::En => "I don't know your birth details yet. Add yourself first, for example: \
                     add me to PARABOLA, born the 3rd of March 1990 at 7:30 pm in Lagos."
                        .to_string(),
                }),
        }
    };
    let (name_a, a) = resolve(person_a)?;
    let (name_b, b) = resolve(Some(person_b))?;
    let cmp = crate::sparse::compute_chart_comparison(&query_from_record(&a), &query_from_record(&b));
    Ok(read_compatibility_in(&cmp, &name_a, &name_b, &lang))
}

/// Saves a person from free text such as "Ana, born 3 March 1990 at 7:30 pm
/// in Lagos". [`name`] overrides the parsed name; `is_self` marks the chart
/// as the user's own; [`category`] is normally "person" or "celebrity" for a
/// public figure.
pub fn add_person_from_text(
    cases_root: &Path,
    text: &str,
    name: Option<&str>,
    is_self: bool,
    category: &str,
) -> Result<InvestigationCase, String> {
    let batch = crate::rival_import::parse_import_text(text, Some("voice"), None)?;
    let draft = batch
        .entries
        .first()
        .ok_or_else(|| "I couldn't hear a birth date in that. Try: born the 3rd of March 1990.".to_string())?;
    let name = name
        .map(str::trim)
        .filter(|n| !n.is_empty() && !is_me(n))
        .map(str::to_string)
        .or_else(|| Some(draft.subject_name.trim().to_string()).filter(|n| !n.is_empty()))
        .unwrap_or_else(|| if is_self { "Me".to_string() } else { "New person".to_string() });
    let mut input: CaseChartInput = draft.to_case_chart_input();
    input.label = name.clone();
    input.role = "natal".to_string();
    input.subject_designation = Some(if is_self { "self" } else { "personal" }.to_string());
    crate::cases::create_case_in_dir(
        cases_root,
        &name,
        if category.trim().is_empty() { "person" } else { category.trim() },
        "",
        vec![],
        None,
        Some(input),
    )
}

/// Where and when a moment is saved.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MomentPlace {
    pub lat: f64,
    pub lon: f64,
    pub location_name: String,
    pub timezone: String,
}

/// Names and saves the chart of `jd_ut` at `place` as a new event case.
/// Without a name it is called after its time and place.
pub fn save_moment(
    cases_root: &Path,
    name: Option<&str>,
    jd_ut: f64,
    place: &MomentPlace,
) -> Result<InvestigationCase, String> {
    let utc = crate::ops::jd_to_utc(jd_ut);
    let local = place
        .timezone
        .parse::<chrono_tz::Tz>()
        .map(|tz| chrono::TimeZone::from_utc_datetime(&tz, &utc).naive_local())
        .unwrap_or(utc);
    use chrono::{Datelike, Timelike};
    let title = name
        .map(str::trim)
        .filter(|n| !n.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| {
            let place_part = if place.location_name.trim().is_empty() {
                String::new()
            } else {
                format!(" · {}", place.location_name.trim())
            };
            format!("Moment {}{place_part}", local.format("%-d %b %Y, %H:%M"))
        });
    // Through serde so every other field takes its declared default.
    let input: CaseChartInput = serde_json::from_value(serde_json::json!({
        "label": title,
        "role": "event",
        "year": local.year(),
        "month": local.month(),
        "day": local.day(),
        "timeType": "EXACT",
        "timeStr": format!("{:02}:{:02}:{:02}", local.hour(), local.minute(), local.second()),
        "locationName": Some(place.location_name.clone()).filter(|s| !s.trim().is_empty()),
        "timezone": Some(place.timezone.clone()).filter(|s| !s.trim().is_empty()),
        "lat": place.lat,
        "lon": place.lon,
        "hsys": "P",
        "jdUtOverride": jd_ut,
        "sourceFormat": "moment",
        "subjectDesignation": "event",
    }))
    .map_err(|e| e.to_string())?;
    crate::cases::create_case_in_dir(cases_root, &title, "event", "", vec!["moment".to_string()], None, Some(input))
}

/// Names and saves the chart of a moment described in free text
/// ("4 July 1776 at 12:00 pm in Philadelphia"), as spoken to an assistant.
/// The date, time and place are parsed with the same extractor as a shared
/// chart, then saved as an event rather than a person.
pub fn save_moment_from_text(
    cases_root: &Path,
    text: &str,
    name: Option<&str>,
) -> Result<InvestigationCase, String> {
    let clean = text.trim();
    if clean.is_empty() {
        return Err("Tell me the date, and if you know it, the time and place.".to_string());
    }
    let batch = crate::rival_import::parse_import_text(clean, Some("voice"), None)?;
    let draft = batch.entries.first().ok_or_else(|| {
        "I couldn't hear a date in that. Try: 4 July 1776 at 12:00 pm in Philadelphia.".to_string()
    })?;
    let mut input: CaseChartInput = draft.to_case_chart_input();
    let title = name
        .map(str::trim)
        .filter(|n| !n.is_empty())
        .map(str::to_string)
        .or_else(|| {
            let subject = draft.subject_name.trim();
            (!subject.is_empty() && !subject.starts_with("Extracted Chart")).then(|| subject.to_string())
        })
        .unwrap_or_else(|| {
            let date = chrono::NaiveDate::from_ymd_opt(
                draft.year,
                draft.month.unwrap_or(1),
                draft.day.unwrap_or(1),
            )
            .map(|d| d.format("%-d %b %Y").to_string())
            .unwrap_or_else(|| draft.year.to_string());
            match draft.location_name.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
                Some(place) => format!("Moment {date} · {place}"),
                None => format!("Moment {date}"),
            }
        });
    input.label = title.clone();
    input.role = "event".to_string();
    input.subject_designation = Some("event".to_string());
    crate::cases::create_case_in_dir(
        cases_root,
        &title,
        "event",
        "",
        vec!["moment".to_string()],
        None,
        Some(input),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp() -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!(
            "parabola_connections_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn voice_flow_adds_people_reads_compatibility_and_saves_moments() {
        let root = tmp();
        // No self chart yet: a spoken, helpful error.
        let err = compatibility_between(&root, None, None, "Ana").unwrap_err();
        assert!(err.contains("Ana") || err.contains("Add yourself"), "{err}");

        let me = add_person_from_text(&root, "born 15 May 1990 at 14:30 in London", Some("me"), true, "person").unwrap();
        assert_eq!(me.charts[0].subject_designation, "self");
        let ana = add_person_from_text(&root, "Ana, born 3 March 1991 at 7:30 pm in Lagos", None, false, "person").unwrap();
        assert_eq!(ana.title, "Ana");

        let r = compatibility_between(&root, None, Some("me"), "ana").unwrap();
        assert_eq!(r.name_a, "You");
        assert_eq!(r.name_b, "Ana");
        assert!((1..=99).contains(&r.score));
        assert!(!r.verdict.is_empty());
        assert!(r.spoken.starts_with("You and Ana:"), "{}", r.spoken);
        assert!(!r.strengths.is_empty() || !r.challenges.is_empty());

        let m = save_moment(
            &root,
            None,
            2_460_000.5,
            &MomentPlace {
                lat: 51.5,
                lon: -0.12,
                location_name: "London".into(),
                timezone: "Europe/London".into(),
            },
        )
        .unwrap();
        assert!(m.title.starts_with("Moment ") && m.title.ends_with(" · London"), "{}", m.title);
        assert!((m.charts[0].jd_ut - 2_460_000.5).abs() < 1e-6);
        let named = save_moment(&root, Some("Our first date"), 2_460_000.5, &MomentPlace::default()).unwrap();
        assert_eq!(named.title, "Our first date");

        // An assistant can find a saved chart by the name someone says.
        let by_first_name = find_case(&root, "Ana").expect("Ana by first name");
        assert_eq!(by_first_name.id, ana.id);
        let by_lowercase = find_case(&root, "ana").expect("Ana case-insensitively");
        assert_eq!(by_lowercase.id, ana.id);
        assert!(find_case(&root, "Nobody Here").is_none());

        // A public figure is saved under the celebrity category.
        let figure = add_person_from_text(
            &root,
            "Alexander Hamilton, born 11 January 1757 in Charlestown, Nevis",
            Some("Alexander Hamilton"),
            false,
            "celebrity",
        )
        .unwrap();
        assert_eq!(figure.category, "celebrity");
        assert_eq!(find_case(&root, "Alexander Hamilton").unwrap().id, figure.id);
        assert_eq!(find_case(&root, "Alexander").unwrap().id, figure.id);

        // Arbitrary date, time and place, not just right now.
        let declaration = save_moment_from_text(
            &root,
            "4 July 1776 at 12:00 pm in Philadelphia",
            Some("Declaration of Independence"),
        )
        .unwrap();
        assert_eq!(declaration.title, "Declaration of Independence");
        assert_eq!(declaration.category, "event");
        assert_eq!(declaration.charts[0].role, "event");
        assert!(declaration.charts[0]
            .location_name
            .as_deref()
            .unwrap_or("")
            .contains("Philadelphia"));
        assert_eq!(declaration.charts[0].year, 1776);

        // Without a name, it is called after the moment itself.
        let nameless = save_moment_from_text(&root, "16 December 1773 in Boston", None).unwrap();
        assert!(
            nameless.title.starts_with("Moment 16 Dec 1773"),
            "{}",
            nameless.title
        );
        std::fs::remove_dir_all(&root).ok();
    }


    #[test]
    fn hindi_and_tamil_readings_lead_with_guna_milan() {
        let q = |y, m, d| -> SparseChartQuery {
            serde_json::from_value(serde_json::json!({
                "year": y, "month": m, "day": d, "timeType": "exact", "timeStr": "07:30",
                "lat": 13.08, "lon": 80.27, "timezone": "Asia/Kolkata", "hsys": "W"
            }))
            .unwrap()
        };
        let cmp = crate::sparse::compute_chart_comparison(&q(1990, 3, 3), &q(1992, 11, 21));
        let en = read_compatibility_in(&cmp, "You", "Meena", "en");
        let hi = read_compatibility_in(&cmp, "You", "Meena", "hi");
        let ta = read_compatibility_in(&cmp, "You", "Meena", "ta_IN");
        let g = en.ashtakoota.as_ref().expect("guna milan");
        assert!(g.total_points >= 0.0 && g.total_points <= 36.0);
        assert_eq!(en, read_compatibility(&cmp, "You", "Meena"));
        assert!(en.spoken.starts_with("You and Meena:"), "{}", en.spoken);
        assert!(hi.spoken.starts_with("आप और Meena: अष्टकूट गुण मिलान में 36 में से"), "{}", hi.spoken);
        assert!(ta.spoken.starts_with("நீங்கள் மற்றும் Meena: அஷ்டகூட பொருத்தத்தில் 36-க்கு"), "{}", ta.spoken);
        assert_eq!((hi.lang.as_str(), ta.lang.as_str(), hi.score), ("hi", "ta", en.score));
        // Every line is in the reader's script, not English.
        for line in hi.strengths.iter().chain(&hi.challenges) {
            assert!(line.chars().any(|c| ('\u{0900}'..='\u{097F}').contains(&c)), "{line}");
        }
        for line in ta.strengths.iter().chain(&ta.challenges) {
            assert!(line.chars().any(|c| ('\u{0B80}'..='\u{0BFF}').contains(&c)), "{line}");
        }
    }

    #[test]
    fn every_phrase_is_translated() {
        let mut ens = vec![];
        for (a, b) in [("Moon", "Sun"), ("Moon", "Moon"), ("Mars", "Venus"), ("Sun", "Venus"), ("Moon", "Venus"),
            ("Venus", "Venus"), ("Mars", "Mars"), ("Sun", "Sun"), ("Mars", "Moon"), ("Mars", "Sun"),
            ("Mercury", "Mercury"), ("Jupiter", "Sun"), ("Saturn", "Moon")] {
            for h in [true, false] {
                ens.extend(pair_meaning(a, b, h));
            }
        }
        for en in ens {
            assert_ne!(Lang::Hi.tr(en), en, "untranslated: {en}");
            assert_ne!(Lang::Ta.tr(en), en, "untranslated: {en}");
        }
    }

    #[test]
    fn harmony_scores_above_tension() {
        use crate::sparse::{CrossAspect, compute_chart_comparison};
        let q = |m: u32| SparseChartQuery {
            zodiac_mode: None,
            year: 1990,
            month: Some(m),
            day: Some(1),
            time_type: "EXACT".into(),
            time_str: Some("12:00".into()),
            location_name: None,
            lat: Some(0.0),
            lon: Some(0.0),
            timezone: Some("UTC".into()),
            hsys: "P".into(),
            sidereal_ayanamsa: None,
            body_ids: vec![],
            sidereal_config: None,
        };
        let mut cmp = compute_chart_comparison(&q(1), &q(5));
        let mk = |kind: &str| CrossAspect {
            body_a: "Venus".into(),
            body_b: "Mars".into(),
            aspect_name: kind.into(),
            exact_angle: 0.0,
            orb_deg: 0.5,
            certain: true,
        };
        cmp.cross_aspects = vec![mk("Trine"), mk("Sextile")];
        let good = read_compatibility(&cmp, "You", "Ana");
        cmp.cross_aspects = vec![mk("Square"), mk("Square")];
        let hard = read_compatibility(&cmp, "You", "Ana");
        assert!(good.score > hard.score, "{} vs {}", good.score, hard.score);
        assert!(good.strengths[0].contains("chemistry"), "{:?}", good.strengths);
        assert!(hard.challenges[0].starts_with("Your Venus challenges Ana's Mars"), "{:?}", hard.challenges);
    }
}
