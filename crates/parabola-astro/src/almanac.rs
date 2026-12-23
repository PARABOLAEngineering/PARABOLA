//! Planting by the signs: the American folk almanac's day-by-day Moon sign, phase and
//! Man of Signs, and the farm and household jobs each day favours or forbids.
//!
//! Heritage lore, not agronomy. The rules are our own short paraphrases of what the
//! sources record; where they disagree both are kept and marked `Disputed`.
//! Sources: Foxfire students, *Planting by the Signs* (Foxfire interviews with Lon Dover,
//! Mary Cabe, Elvin Cabe, Harley Carpenter and others); the Frank C. Brown Collection of
//! North Carolina Folklore, vols 6-7; Wayland Hand (1957) via John Richards, *Esoterica*
//! VIII (2006); Rachel Abbott Davis, *Going By the Signs*; A. F. Seward, *Planting,
//! Harvesting and Surgical Operations According to the Signs* (1920); Sarah L. Hall,
//! *Sown in the Stars* (Southern Cultures); Gerald Milnes, *Signs, Cures & Witchery*
//! (2007); New World Witchery's folk astrology series; Transylvania County Library.
//!
//! Most American almanacs give the Moon's tropical sign, the default here; a sidereal
//! ayanamsa gives the sign closer to the stars the Moon is actually among.

use chrono::{Datelike, Duration, NaiveDate, NaiveDateTime, NaiveTime, Weekday};
use chrono_tz::Tz;
use serde::{Deserialize, Serialize};

use crate::chart_calc::ayanamsa_from_swe_code;
use crate::chart_model::{ZodiacCalculation, local_to_utc_in_tz};
use crate::lunations::{EphemerisConfig, moon_lon};
use laminar_one::bindings::{SE_MOON, SE_SUN};

const UNIX_EPOCH_JD: f64 = 2_440_587.5;

/// The Man of Signs: the body part each sign rules, Aries first.
pub const BODY_PARTS: [&str; 12] = [
    "head", "neck", "arms", "breast", "heart", "bowels", "loins", "secrets", "thighs", "knees", "legs", "feet",
];

/// Every job the almanac rates, in display order.
pub const JOBS: [&str; 16] = [
    "plant_above", "plant_root", "transplant", "graft", "flowers", "weed", "harvest", "can", "kraut",
    "cut_timber", "set_posts", "hair", "wean", "castrate", "butcher", "set_eggs",
];

/// English name of a job for notifications ("plant root crops"); the app translates its own.
pub fn job_label(job: &str) -> &'static str {
    match job {
        "plant_above" => "plant above-ground crops",
        "plant_root" => "plant root crops",
        "transplant" => "transplant",
        "graft" => "graft",
        "flowers" => "plant flowers",
        "weed" => "weed and clear",
        "harvest" => "harvest and store",
        "can" => "can and pickle",
        "kraut" => "make kraut",
        "cut_timber" => "cut timber",
        "set_posts" => "set posts and lay shingles",
        "hair" => "cut hair",
        "wean" => "wean",
        "castrate" => "castrate or dehorn",
        "butcher" => "butcher",
        "set_eggs" => "set eggs",
        _ => "work by the signs",
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Stance {
    Favour,
    Avoid,
    /// Sources disagree; shown, but it does not move the rating.
    Disputed,
}

/// What a rule looks at: the day's governing sign, quarter and events.
struct Ctx {
    sign: usize,
    quarter: u8,
    waxing: bool,
    quarter_change: bool,
    new_moon: bool,
    full_moon: bool,
    sunday: bool,
}

struct Rule {
    id: &'static str,
    jobs: &'static [&'static str],
    weight: i32,
    stance: Stance,
    when: fn(&Ctx) -> bool,
    text: &'static str,
}

const PLANTING: &[&str] = &["plant_above", "plant_root", "transplant", "flowers"];

fn water(s: usize) -> bool {
    matches!(s, 3 | 7 | 11)
}
fn semi_fruitful(s: usize) -> bool {
    matches!(s, 1 | 6 | 9)
}
fn barren(s: usize) -> bool {
    !water(s) && !semi_fruitful(s)
}
/// Thighs down to the feet: "the signs going down".
fn low(s: usize) -> bool {
    s >= 8
}

/// "fruitful" | "semi_fruitful" | "barren" for a sign index.
pub fn fertility(sign: usize) -> &'static str {
    if water(sign) {
        "fruitful"
    } else if semi_fruitful(sign) {
        "semi_fruitful"
    } else {
        "barren"
    }
}

#[rustfmt::skip]
const RULES: &[Rule] = &[
    // Shared sign ratings.
    Rule { id: "fruitful", jobs: PLANTING, weight: 2, stance: Stance::Favour, when: |c| water(c.sign),
        text: "Moon in a fruitful water sign (Cancer, Scorpio, Pisces), the best planting signs. Seward called Cancer the most fruitful of all." },
    Rule { id: "semi_fruitful", jobs: PLANTING, weight: 1, stance: Stance::Favour, when: |c| semi_fruitful(c.sign),
        text: "Moon in a middling sign (Taurus, Libra, Capricorn), fair for hardy crops and roots." },
    Rule { id: "barren", jobs: &["plant_above", "plant_root", "transplant", "graft", "flowers"], weight: -2, stance: Stance::Avoid, when: |c| barren(c.sign),
        text: "Barren sign: seed sown now comes up poorly. Save the day for clearing and weeding." },
    Rule { id: "quarter_change", jobs: &["plant_above", "plant_root", "transplant", "graft", "flowers"], weight: -2, stance: Stance::Avoid, when: |c| c.quarter_change,
        text: "The Moon changes quarter today. Foxfire informants never planted on such a day, nor on the first day of the new Moon." },
    Rule { id: "virgo_flowers", jobs: &["plant_above", "plant_root"], weight: -2, stance: Stance::Avoid, when: |c| c.sign == 5,
        text: "Signs in the bowels, 'the flowers' (Virgo): crops bloom themselves out, or beans and corn speck and rot." },
    // Above-ground crops.
    Rule { id: "light_above", jobs: &["plant_above"], weight: 2, stance: Stance::Favour, when: |c| c.waxing,
        text: "Light of the Moon (waxing): plant crops that bear above ground, so they grow up with it." },
    Rule { id: "dark_above", jobs: &["plant_above"], weight: -2, stance: Stance::Avoid, when: |c| !c.waxing,
        text: "Dark of the Moon (waning): the old rule keeps these days for root crops." },
    Rule { id: "corn_old_moon", jobs: &["plant_above"], weight: 0, stance: Stance::Disputed, when: |c| !c.waxing,
        text: "For corn some said the reverse: on the full or old Moon it grows shorter with fuller ears, while new-Moon corn runs tall with small ears at the top." },
    Rule { id: "leo_corn", jobs: &["plant_above"], weight: -1, stance: Stance::Avoid, when: |c| c.sign == 4,
        text: "Corn planted in Leo makes a hard round stalk and small ears." },
    Rule { id: "gemini_vines", jobs: &["plant_above"], weight: 0, stance: Stance::Disputed, when: |c| c.sign == 2,
        text: "Some gardeners plant beans, cucumbers and other vines 'in the arms' (Gemini) so they reach and climb, though the lists call Gemini barren." },
    // Root crops.
    Rule { id: "dark_root", jobs: &["plant_root"], weight: 2, stance: Stance::Favour, when: |c| !c.waxing,
        text: "Dark of the Moon (waning): plant root crops so the growth goes down. Less vine, more potatoes." },
    Rule { id: "light_root", jobs: &["plant_root"], weight: -1, stance: Stance::Avoid, when: |c| c.waxing,
        text: "Light of the Moon: root crops planted now make vine instead of roots." },
    Rule { id: "potatoes_low", jobs: &["plant_root"], weight: 1, stance: Stance::Favour, when: |c| c.sign == 9 || c.sign == 11,
        text: "Potatoes do well with the signs in the feet (Pisces) or the knees (Capricorn, a dry, productive earth sign)." },
    Rule { id: "potatoes_nubs", jobs: &["plant_root"], weight: 0, stance: Stance::Disputed, when: |c| c.sign == 11,
        text: "Other Foxfire voices warn that potatoes planted in the feet grow toe-like nubs, and plant them on a dark night in March instead." },
    Rule { id: "peas_increase", jobs: &["plant_root"], weight: 0, stance: Stance::Disputed, when: |c| c.waxing,
        text: "Pennsylvania Dutch lore plants peas and potatoes on the increase of the Moon instead." },
    // Transplanting and grafting.
    Rule { id: "death_signs", jobs: &["transplant"], weight: -3, stance: Stance::Avoid, when: |c| c.sign == 0 || c.sign == 4,
        text: "Head and heart (Aries, Leo) are the death signs for transplanting." },
    Rule { id: "graft_quarter", jobs: &["graft"], weight: 1, stance: Stance::Favour, when: |c| c.quarter <= 2,
        text: "Graft in the first or second quarter, just before the sap rises." },
    Rule { id: "graft_sign", jobs: &["graft"], weight: 2, stance: Stance::Favour, when: |c| water(c.sign) || c.sign == 9,
        text: "Graft in a fruitful water sign or in Capricorn." },
    Rule { id: "graft_sunday", jobs: &["graft"], weight: -1, stance: Stance::Avoid, when: |c| c.sunday,
        text: "Some never grafted or planted on Sunday, a barren, hot sun-day." },
    // Flowers.
    Rule { id: "flowers_libra", jobs: &["flowers"], weight: 2, stance: Stance::Favour, when: |c| c.sign == 6,
        text: "Libra, the airy sign of beauty, is the flower sign." },
    Rule { id: "flowers_quarter", jobs: &["flowers"], weight: 1, stance: Stance::Favour, when: |c| c.quarter <= 2,
        text: "Flowers set in the first quarter bloom best; from the second quarter to the full Moon if you want seed." },
    // Weeding, clearing, killing pests.
    Rule { id: "weed_barren", jobs: &["weed"], weight: 2, stance: Stance::Favour, when: |c| barren(c.sign),
        text: "Barren sign: what you cut, pull or kill now stays gone, and the work stays done." },
    Rule { id: "weed_waning", jobs: &["weed"], weight: 1, stance: Stance::Favour, when: |c| !c.waxing,
        text: "Old Moon: a time to destroy rather than grow." },
    Rule { id: "weed_fourth", jobs: &["weed"], weight: 1, stance: Stance::Favour, when: |c| c.quarter == 4,
        text: "Fourth quarter: the time to turn sod, pull weeds and destroy." },
    Rule { id: "weed_fruitful", jobs: &["weed"], weight: -1, stance: Stance::Avoid, when: |c| water(c.sign),
        text: "Fruitful sign: better kept for sowing; what you cut may come back." },
    // Harvesting and storing.
    Rule { id: "harvest_waning", jobs: &["harvest"], weight: 2, stance: Stance::Favour, when: |c| !c.waxing,
        text: "Gather on the old Moon: bruised apples and pears dry instead of rotting, and hay dries about a third faster." },
    Rule { id: "harvest_water", jobs: &["harvest"], weight: -2, stance: Stance::Avoid, when: |c| water(c.sign),
        text: "Never gather fruit in a watery sign, Hand's Appalachian collection says: it will spoil." },
    Rule { id: "harvest_new_moon", jobs: &["harvest"], weight: -2, stance: Stance::Avoid, when: |c| c.new_moon,
        text: "Nor at the new Moon, for the same reason." },
    Rule { id: "harvest_roots_low", jobs: &["harvest"], weight: 1, stance: Stance::Favour, when: |c| c.quarter == 4 && (c.sign == 9 || c.sign == 11),
        text: "Foxfire: gather roots in the last quarter with the signs in the knees or feet. The feet are a water sign, which other sources say spoils a harvest." },
    // Canning, pickling, kraut.
    Rule { id: "can_last_quarter", jobs: &["can"], weight: 2, stance: Stance::Favour, when: |c| c.quarter == 4,
        text: "Can, preserve and pickle in the last quarter." },
    Rule { id: "pickle_bowels", jobs: &["can", "kraut"], weight: -2, stance: Stance::Avoid, when: |c| c.sign == 5,
        text: "Pickles put up with the signs in the bowels spoil (the Brown collection says it of beets)." },
    Rule { id: "kraut_increase", jobs: &["kraut"], weight: 2, stance: Stance::Favour, when: |c| c.waxing,
        text: "Make kraut on the increase of the Moon so the brine rises over it." },
    Rule { id: "kraut_decrease", jobs: &["kraut"], weight: -2, stance: Stance::Avoid, when: |c| !c.waxing,
        text: "On the decrease the water won't rise and the kraut spoils." },
    Rule { id: "kraut_vs_pickles", jobs: &["kraut", "can"], weight: 0, stance: Stance::Disputed, when: |c| c.quarter == 4,
        text: "Foxfire puts pickling in the last quarter, while the Brown collection makes kraut only on the increase. Families followed their own almanac." },
    // Timber, posts, shingles.
    Rule { id: "timber_waning", jobs: &["cut_timber"], weight: 2, stance: Stance::Favour, when: |c| !c.waxing,
        text: "Cut timber, posts and shingle wood on the old Moon: drier wood that won't spew water in the fire." },
    Rule { id: "timber_waxing", jobs: &["cut_timber"], weight: -2, stance: Stance::Avoid, when: |c| c.waxing,
        text: "Wood cut on the new or growing Moon holds its sap, warps and rots, and the stump sprouts again." },
    Rule { id: "timber_barren", jobs: &["cut_timber"], weight: 1, stance: Stance::Favour, when: |c| barren(c.sign),
        text: "A barren, dry sign (Leo above all) keeps cut brush and stumps from growing back." },
    Rule { id: "deaden_heart", jobs: &["cut_timber"], weight: 1, stance: Stance::Favour, when: |c| c.sign == 4 && !c.waxing,
        text: "Deaden trees on the dark nights with the signs in the heart; May was the month for it." },
    Rule { id: "posts_waning", jobs: &["set_posts"], weight: 2, stance: Stance::Favour, when: |c| !c.waxing,
        text: "Set posts and lay shingles on the old Moon: the post settles tight and shingles lie flat." },
    Rule { id: "posts_waxing", jobs: &["set_posts"], weight: -2, stance: Stance::Avoid, when: |c| c.waxing,
        text: "On the growing Moon a post hole has dirt left over, the post works loose and shingles curl." },
    Rule { id: "posts_low", jobs: &["set_posts"], weight: 1, stance: Stance::Favour, when: |c| c.sign >= 9,
        text: "Signs low in the body (knees, legs, feet) keep posts down and roofs in place." },
    // Hair.
    Rule { id: "hair_waxing", jobs: &["hair"], weight: 2, stance: Stance::Favour, when: |c| c.waxing,
        text: "Hair cut on the growing Moon grows back fast." },
    Rule { id: "hair_full", jobs: &["hair"], weight: 1, stance: Stance::Favour, when: |c| c.full_moon,
        text: "Hair cut at the full Moon grows fastest of all." },
    Rule { id: "hair_waning", jobs: &["hair"], weight: -2, stance: Stance::Avoid, when: |c| !c.waxing,
        text: "Cut on the waning Moon, some said, and it thins or falls out." },
    // Weaning, castrating, butchering.
    Rule { id: "wean_low", jobs: &["wean"], weight: 2, stance: Stance::Favour, when: |c| low(c.sign),
        text: "Wean when the signs are going down the legs to the feet, so the fretting passes off." },
    Rule { id: "wean_head_heart", jobs: &["wean"], weight: -3, stance: Stance::Avoid, when: |c| c.sign == 0 || c.sign == 4,
        text: "Never wean with the signs in the head or the heart." },
    Rule { id: "castrate_low", jobs: &["castrate"], weight: 1, stance: Stance::Favour, when: |c| low(c.sign),
        text: "Castrate and dehorn with the signs below the loins, for less bleeding and less stress." },
    Rule { id: "castrate_feet", jobs: &["castrate"], weight: 1, stance: Stance::Favour, when: |c| c.sign == 11,
        text: "Best in the feet, so the influence has gone down and out." },
    Rule { id: "castrate_loins", jobs: &["castrate"], weight: -3, stance: Stance::Avoid, when: |c| c.sign == 6 || c.sign == 7,
        text: "Never with the signs in the loins or the secrets: heavy bleeding was feared." },
    Rule { id: "castrate_upper", jobs: &["castrate"], weight: -2, stance: Stance::Avoid, when: |c| c.sign <= 5,
        text: "Not with the signs in the head, chest, heart or bowels. The oldest rule: leave alone the part the Moon rules." },
    Rule { id: "castrate_change", jobs: &["castrate"], weight: -1, stance: Stance::Avoid, when: |c| c.quarter_change,
        text: "One Foxfire informant blamed a lost hog on the Moon changing during the work." },
    Rule { id: "butcher_waxing", jobs: &["butcher"], weight: 2, stance: Stance::Favour, when: |c| c.waxing,
        text: "Butcher on the growing Moon so the meat won't shrink or curl in the pan." },
    Rule { id: "butcher_low", jobs: &["butcher"], weight: 1, stance: Stance::Favour, when: |c| low(c.sign),
        text: "With the signs low, below the bowels, toward the knees and feet." },
    // Hens.
    Rule { id: "eggs_cancer", jobs: &["set_eggs"], weight: 3, stance: Stance::Favour, when: |c| c.sign == 3,
        text: "Set eggs under a hen with the Moon in fruitful Cancer for chicks that mature fast and lay well." },
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PhaseEventKind {
    NewMoon,
    FirstQuarter,
    FullMoon,
    LastQuarter,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmanacSignChange {
    pub jd_ut: f64,
    /// "HH:MM" in the requested time zone.
    pub local_time: String,
    pub from_sign: u8,
    pub to_sign: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmanacPhaseEvent {
    pub jd_ut: f64,
    pub local_time: String,
    pub kind: PhaseEventKind,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmanacReason {
    pub rule: String,
    pub stance: Stance,
    /// English; the app shows its own translation of `rule` when it has one.
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmanacJobVerdict {
    pub job: String,
    pub score: i32,
    /// "best" | "good" | "neutral" | "avoid"
    pub verdict: String,
    pub reasons: Vec<AlmanacReason>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmanacDay {
    /// Local civil date, "YYYY-MM-DD".
    pub date: String,
    pub jd_start: f64,
    pub jd_end: f64,
    /// The sign that holds most of the day (the one at the day's midpoint), Aries = 0.
    pub sign: u8,
    pub sign_name: String,
    pub body_part: String,
    /// "fire" | "earth" | "air" | "water"
    pub element: String,
    /// "fruitful" | "semi_fruitful" | "barren"
    pub fertility: String,
    pub sign_changes: Vec<AlmanacSignChange>,
    /// Sun-Moon elongation at the day's midpoint, 0..360.
    pub phase_deg: f64,
    /// 1..=4 at the day's midpoint.
    pub quarter: u8,
    /// Waxing is the "light of the Moon", waning the "dark of the Moon".
    pub waxing: bool,
    pub phase_events: Vec<AlmanacPhaseEvent>,
    pub jobs: Vec<AlmanacJobVerdict>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AlmanacBestDay {
    pub date: String,
    pub score: i32,
    pub verdict: String,
    pub sign: u8,
    pub sign_name: String,
    pub body_part: String,
    pub quarter: u8,
    pub waxing: bool,
    pub jd_start: f64,
    pub reasons: Vec<AlmanacReason>,
}

fn verdict(score: i32) -> &'static str {
    match score {
        s if s >= 3 => "best",
        s if s >= 1 => "good",
        0 => "neutral",
        _ => "avoid",
    }
}

/// Tropical (Moon, Sun) longitudes from the engine's fast batch path.
fn moon_sun(jd: f64) -> (f64, f64) {
    let p = crate::ops::compute_planet_positions(jd, &[SE_MOON as i32, SE_SUN as i32]);
    (p.first().map_or(0.0, |b| b.lon), p.get(1).map_or(0.0, |b| b.lon))
}

/// Ayanamsa in degrees at `jd`: tropical minus sidereal Moon from the engine.
fn ayanamsa_deg(jd: f64, code: i32) -> f64 {
    let sid = EphemerisConfig {
        zodiac: ZodiacCalculation::Sidereal { ayanamsa: ayanamsa_from_swe_code(code) },
        sidereal_config: None,
    };
    (moon_lon(jd, &EphemerisConfig::default()) - moon_lon(jd, &sid) + 180.0).rem_euclid(360.0) - 180.0
}

fn ndt_to_jd(t: NaiveDateTime) -> f64 {
    t.and_utc().timestamp() as f64 / 86_400.0 + UNIX_EPOCH_JD
}

fn local_hhmm(jd: f64, tz: Tz) -> String {
    let secs = ((jd - UNIX_EPOCH_JD) * 86_400.0).round() as i64;
    chrono::DateTime::from_timestamp(secs, 0)
        .map(|t| t.with_timezone(&tz).format("%H:%M").to_string())
        .unwrap_or_default()
}

/// Earliest time in `(a, b]` where `f` differs from `f(a)`, to a few seconds; `f` must
/// change at most once in the window (true for Moon signs and quarters within a day).
fn find_change(a: f64, b: f64, f: impl Fn(f64) -> usize) -> f64 {
    let start = f(a);
    let (mut lo, mut hi) = (a, b);
    for _ in 0..16 {
        let mid = 0.5 * (lo + hi);
        if f(mid) == start { lo = mid } else { hi = mid }
    }
    hi
}

fn rate(job: &str, ctx: &Ctx) -> AlmanacJobVerdict {
    let mut score = 0;
    let mut reasons = Vec::new();
    for r in RULES.iter().filter(|r| r.jobs.contains(&job) && (r.when)(ctx)) {
        score += r.weight;
        reasons.push(AlmanacReason { rule: r.id.into(), stance: r.stance, text: r.text.into() });
    }
    AlmanacJobVerdict { job: job.into(), score, verdict: verdict(score).into(), reasons }
}

/// Local midnight of `date` in `tz`, as a JD (UT).
fn local_midnight_jd(date: NaiveDate, tz: Tz) -> Option<f64> {
    local_to_utc_in_tz(tz, date.and_time(NaiveTime::MIN)).map(ndt_to_jd)
}

/// One almanac page per local day from `start` for `days` days (at most 400).
/// `sidereal_ayanamsa` is a Swiss-style ayanamsa code, or `None` for tropical signs.
pub fn compute_almanac(start: &str, days: u32, tz_name: &str, sidereal_ayanamsa: Option<i32>) -> Result<Vec<AlmanacDay>, String> {
    let start = NaiveDate::parse_from_str(start.trim(), "%Y-%m-%d").map_err(|_| format!("Start date must be YYYY-MM-DD, got '{start}'"))?;
    let tz: Tz = tz_name.trim().parse().map_err(|_| format!("Unknown time zone '{tz_name}'"))?;
    if days == 0 || days > 400 {
        return Err("days must be between 1 and 400".into());
    }
    // The sidereal path is far slower per call, and the ayanamsa drifts under a minute of
    // arc a year, so it is sampled at both ends of the range and interpolated.
    let end = start + Duration::days(days as i64);
    let ayan = match sidereal_ayanamsa {
        Some(code) => {
            let (ja, jb) = (local_midnight_jd(start, tz).unwrap_or(0.0), local_midnight_jd(end, tz).unwrap_or(1.0));
            let (a, b) = (ayanamsa_deg(ja, code), ayanamsa_deg(jb, code));
            Some((ja, a, (b - a) / (jb - ja)))
        }
        None => None,
    };
    let sid_lon = |jd: f64| {
        let m = moon_sun(jd).0;
        ayan.map_or(m, |(ja, a, rate)| m - a - rate * (jd - ja)).rem_euclid(360.0)
    };
    let sign_at = |jd: f64| ((sid_lon(jd) / 30.0).floor() as usize) % 12;
    // The Sun-Moon angle is the same in either zodiac.
    let phase_at = |jd: f64| {
        let (m, s) = moon_sun(jd);
        (m - s).rem_euclid(360.0)
    };
    let quarter_at = |jd: f64| ((phase_at(jd) / 90.0).floor() as usize) % 4;

    let mut out = Vec::with_capacity(days as usize);
    let mut date = start;
    let mut jd0 = local_midnight_jd(date, tz).ok_or("Could not resolve local midnight")?;
    for _ in 0..days {
        let next = date + Duration::days(1);
        let jd1 = local_midnight_jd(next, tz).ok_or("Could not resolve local midnight")?;
        let (s0, s1) = (sign_at(jd0), sign_at(jd1));
        let sign_changes = if s0 != s1 {
            let t = find_change(jd0, jd1, sign_at);
            vec![AlmanacSignChange { jd_ut: t, local_time: local_hhmm(t, tz), from_sign: s0 as u8, to_sign: s1 as u8 }]
        } else {
            Vec::new()
        };
        let (q0, q1) = (quarter_at(jd0), quarter_at(jd1));
        let phase_events = if q0 != q1 {
            let t = find_change(jd0, jd1, quarter_at);
            let kind = [PhaseEventKind::NewMoon, PhaseEventKind::FirstQuarter, PhaseEventKind::FullMoon, PhaseEventKind::LastQuarter][q1];
            vec![AlmanacPhaseEvent { jd_ut: t, local_time: local_hhmm(t, tz), kind }]
        } else {
            Vec::new()
        };
        let mid = 0.5 * (jd0 + jd1);
        let sign = sign_at(mid);
        let phase_deg = phase_at(mid);
        let quarter = (phase_deg / 90.0).floor() as u8 % 4 + 1;
        let ctx = Ctx {
            sign,
            quarter,
            waxing: phase_deg < 180.0,
            quarter_change: !phase_events.is_empty(),
            new_moon: phase_events.iter().any(|e| e.kind == PhaseEventKind::NewMoon),
            full_moon: phase_events.iter().any(|e| e.kind == PhaseEventKind::FullMoon),
            sunday: date.weekday() == Weekday::Sun,
        };
        let s = crate::zodiac::Sign::from_index(sign);
        out.push(AlmanacDay {
            date: date.format("%Y-%m-%d").to_string(),
            jd_start: jd0,
            jd_end: jd1,
            sign: sign as u8,
            sign_name: crate::zodiac::sign_name(sign).to_string(),
            body_part: BODY_PARTS[sign].into(),
            element: format!("{:?}", s.element()).to_lowercase(),
            fertility: fertility(sign).into(),
            sign_changes,
            phase_deg,
            quarter,
            waxing: ctx.waxing,
            phase_events,
            jobs: JOBS.iter().map(|j| rate(j, &ctx)).collect(),
        });
        date = next;
        jd0 = jd1;
    }
    Ok(out)
}

/// The almanac's "best days" table for one job: good and best days in the window,
/// highest rated first, then soonest.
pub fn best_days(job: &str, start: &str, days: u32, tz_name: &str, sidereal_ayanamsa: Option<i32>, limit: usize) -> Result<Vec<AlmanacBestDay>, String> {
    if !JOBS.contains(&job) {
        return Err(format!("Unknown almanac job '{job}'"));
    }
    let mut hits: Vec<AlmanacBestDay> = compute_almanac(start, days, tz_name, sidereal_ayanamsa)?
        .into_iter()
        .filter_map(|d| {
            let v = d.jobs.into_iter().find(|v| v.job == job)?;
            (v.score >= 1).then(|| AlmanacBestDay {
                date: d.date,
                score: v.score,
                verdict: v.verdict,
                sign: d.sign,
                sign_name: d.sign_name,
                body_part: d.body_part,
                quarter: d.quarter,
                waxing: d.waxing,
                jd_start: d.jd_start,
                reasons: v.reasons,
            })
        })
        .collect();
    hits.sort_by(|a, b| b.score.cmp(&a.score).then_with(|| a.date.cmp(&b.date)));
    hits.truncate(limit.max(1));
    Ok(hits)
}

#[cfg(test)]
mod tests {
    use super::*;

    const NY: &str = "America/New_York";

    #[test]
    fn rules_cover_every_sign_and_job() {
        for sign in 0..12 {
            let ctx = Ctx { sign, quarter: 1, waxing: true, quarter_change: false, new_moon: false, full_moon: false, sunday: false };
            // Every sign carries some planting rating, and each job has a rule somewhere.
            assert!(!rate("plant_above", &ctx).reasons.is_empty(), "sign {sign} unrated");
            assert!(!BODY_PARTS[sign].is_empty());
        }
        for job in JOBS {
            assert!(RULES.iter().any(|r| r.jobs.contains(&job)), "{job} has no rule");
        }
        for r in RULES {
            assert!(r.jobs.iter().all(|j| JOBS.contains(j)), "{} names an unknown job", r.id);
            assert_eq!(r.weight == 0, r.stance == Stance::Disputed, "{}: disputed rules carry no weight", r.id);
        }
        let ids: std::collections::BTreeSet<_> = RULES.iter().map(|r| r.id).collect();
        assert_eq!(ids.len(), RULES.len(), "rule ids are unique");
        assert_eq!((0..12).filter(|&s| fertility(s) == "fruitful").count(), 3);
        assert_eq!((0..12).filter(|&s| fertility(s) == "barren").count(), 6);
    }

    #[test]
    fn sign_changes_match_the_engines_moon_ingress() {
        let days = compute_almanac("2026-03-01", 60, NY, None).unwrap();
        let changes: Vec<_> = days.iter().flat_map(|d| d.sign_changes.iter().map(move |c| (d, c))).collect();
        assert!(changes.len() >= 25, "about one ingress every 2.5 days, got {}", changes.len());
        for (d, c) in changes {
            assert_eq!(c.to_sign, (c.from_sign + 1) % 12);
            assert!(c.jd_ut > d.jd_start && c.jd_ut <= d.jd_end);
            let ingress = crate::ops::find_planet_ingress(c.jd_ut - 0.5, c.jd_ut + 0.5, SE_MOON as i32, c.to_sign as f64 * 30.0, true)
                .expect("engine finds the same ingress");
            assert!((ingress - c.jd_ut).abs() * 1440.0 < 1.0, "{}: off by {:.2} min", d.date, (ingress - c.jd_ut) * 1440.0);
        }
        // Each day's sign carries on from the last change.
        for w in days.windows(2) {
            if let Some(c) = w[1].sign_changes.first() {
                assert_eq!(c.from_sign, if w[0].sign_changes.is_empty() { w[0].sign } else { w[0].sign_changes[0].to_sign });
            }
        }
    }

    #[test]
    fn light_and_dark_flip_at_new_and_full_moon() {
        let days = compute_almanac("2026-01-01", 90, "UTC", None).unwrap();
        let mut news = 0;
        let mut fulls = 0;
        for w in days.windows(3) {
            let (before, day, after) = (&w[0], &w[1], &w[2]);
            for e in &day.phase_events {
                match e.kind {
                    PhaseEventKind::NewMoon => {
                        news += 1;
                        assert!(!before.waxing && after.waxing, "{}: new Moon flips dark to light", day.date);
                    }
                    PhaseEventKind::FullMoon => {
                        fulls += 1;
                        assert!(before.waxing && !after.waxing, "{}: full Moon flips light to dark", day.date);
                    }
                    _ => {}
                }
            }
        }
        assert!(news >= 2 && fulls >= 2);
        // 2026-01-03 10:03 UT full Moon; 2026-01-18 19:52 UT new Moon.
        let full = days.iter().find(|d| d.date == "2026-01-03").unwrap();
        assert_eq!(full.phase_events[0].kind, PhaseEventKind::FullMoon);
        let new = days.iter().find(|d| d.date == "2026-01-18").unwrap();
        assert_eq!(new.phase_events[0].kind, PhaseEventKind::NewMoon);
    }

    #[test]
    fn verdicts_follow_the_rules() {
        let days = compute_almanac("2026-04-01", 60, NY, None).unwrap();
        for d in &days {
            let job = |id: &str| d.jobs.iter().find(|j| j.job == id).unwrap();
            if d.sign == 0 || d.sign == 4 {
                assert_eq!(job("transplant").verdict, "avoid", "{}: death sign", d.date);
                assert_eq!(job("wean").verdict, "avoid");
            }
            if d.waxing {
                assert!(job("plant_above").reasons.iter().any(|r| r.rule == "light_above"));
                assert!(job("kraut").score > job("can").score || d.sign == 5);
            } else {
                assert!(job("plant_root").reasons.iter().any(|r| r.rule == "dark_root"));
            }
            assert_eq!(d.body_part, BODY_PARTS[d.sign as usize]);
        }
    }

    #[test]
    fn best_days_rank_and_sidereal_shifts_signs() {
        let best = best_days("plant_root", "2026-04-01", 60, NY, None, 5).unwrap();
        assert!(!best.is_empty());
        assert!(best.windows(2).all(|w| w[0].score >= w[1].score));
        assert!(best.iter().all(|b| !b.waxing && b.score >= 1));
        assert!(best_days("dig_moat", "2026-04-01", 10, NY, None, 5).is_err());
        assert!(compute_almanac("2026-04-01", 1, "Mars/Olympus", None).is_err());
        // Fagan-Bradley (code 0) puts the Moon about 25 degrees, roughly one sign, back.
        let trop = compute_almanac("2026-04-01", 30, NY, None).unwrap();
        let sid = compute_almanac("2026-04-01", 30, NY, Some(0)).unwrap();
        let shifted = trop.iter().zip(&sid).filter(|(t, s)| t.sign != s.sign).count();
        assert!(shifted > 15, "only {shifted} days differ");
        assert!(trop.iter().zip(&sid).all(|(t, s)| t.quarter == s.quarter));
    }
}
