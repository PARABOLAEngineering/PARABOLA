//! Curated Catalog of ~150 Traditional & Modern Arabic Parts (Lots).
//!
//! Includes the full curated table from `arabicparts.txt` plus the seven
//! Hermetic Lots (`Fortune`, `Spirit`, `Eros`, `Victory`, `Necessity`,
//! `Courage`, `Nemesis`) with Day/Night (`AM`/`PM`) polarity reversal,
//! house-cusp ruler resolution, fixed zodiac degrees, and dependent-lot terms.

use std::collections::HashMap;

use laminar_one::bindings::{
    SE_CHIRON, SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_NEPTUNE, SE_PLUTO, SE_SATURN,
    SE_SUN, SE_URANUS, SE_VENUS,
};
use laminar_one::sidereal::SiderealConfig;
use serde::{Deserialize, Serialize};

use crate::analysis::{compute_full_chart_analysis_with_options, house_for_longitude};
use crate::bodies::SOUTH_NODE_ID;
use crate::chart_settings::DefaultChartSettings;
use crate::zodiac::{Sign, ZodiacPosition};

#[derive(Copy, Clone, Debug, PartialEq)]
pub enum PartTerm {
    Asc,
    Mc,
    Dsc,
    Ic,
    HouseCusp(u8),
    HouseRuler(u8),
    MoonsHouseRuler,
    Body(i32),
    FixedLon(f64),
    LotFortune,
    LotSpirit,
}

#[derive(Copy, Clone, Debug, PartialEq)]
pub struct PartFormula {
    pub add_a: PartTerm,
    pub add_b: PartTerm,
    pub sub_c: PartTerm,
}

impl PartFormula {
    pub const fn new(add_a: PartTerm, add_b: PartTerm, sub_c: PartTerm) -> Self {
        Self {
            add_a,
            add_b,
            sub_c,
        }
    }

    pub const fn is_traditional(self) -> bool {
        term_is_traditional(self.add_a)
            && term_is_traditional(self.add_b)
            && term_is_traditional(self.sub_c)
    }
}

const fn term_is_traditional(term: PartTerm) -> bool {
    match term {
        PartTerm::Body(id) => {
            id != SE_URANUS as i32
                && id != SE_NEPTUNE as i32
                && id != SE_PLUTO as i32
                && id != SE_CHIRON as i32
        }
        _ => true,
    }
}

const fn p(add_a: PartTerm, add_b: PartTerm, sub_c: PartTerm) -> PartFormula {
    PartFormula::new(add_a, add_b, sub_c)
}

#[derive(Copy, Clone, Debug)]
pub struct ArabicPartDef {
    pub id: &'static str,
    pub name: &'static str,
    pub category: &'static str,
    pub day_formula: PartFormula,
    pub night_formula: Option<PartFormula>,
    pub formula_day_text: &'static str,
    pub formula_night_text: Option<&'static str>,
    pub is_traditional: bool,
    pub requires_houses: bool,
}

const fn def_single(
    id: &'static str,
    name: &'static str,
    category: &'static str,
    formula: PartFormula,
    formula_text: &'static str,
) -> ArabicPartDef {
    let req_houses = term_requires_houses(formula.add_a)
        || term_requires_houses(formula.add_b)
        || term_requires_houses(formula.sub_c);
    ArabicPartDef {
        id,
        name,
        category,
        day_formula: formula,
        night_formula: None,
        formula_day_text: formula_text,
        formula_night_text: None,
        is_traditional: formula.is_traditional(),
        requires_houses: req_houses,
    }
}

const fn def_dn(
    id: &'static str,
    name: &'static str,
    category: &'static str,
    day: PartFormula,
    night: PartFormula,
    day_text: &'static str,
    night_text: &'static str,
) -> ArabicPartDef {
    let req_houses = term_requires_houses(day.add_a)
        || term_requires_houses(day.add_b)
        || term_requires_houses(day.sub_c)
        || term_requires_houses(night.add_a)
        || term_requires_houses(night.add_b)
        || term_requires_houses(night.sub_c);
    ArabicPartDef {
        id,
        name,
        category,
        day_formula: day,
        night_formula: Some(night),
        formula_day_text: day_text,
        formula_night_text: Some(night_text),
        is_traditional: day.is_traditional() && night.is_traditional(),
        requires_houses: req_houses,
    }
}

const fn term_requires_houses(term: PartTerm) -> bool {
    match term {
        PartTerm::Body(_) | PartTerm::FixedLon(_) => false,
        _ => true,
    }
}

const ASC: PartTerm = PartTerm::Asc;
const MC: PartTerm = PartTerm::Mc;
const SUN: PartTerm = PartTerm::Body(SE_SUN as i32);
const MOON: PartTerm = PartTerm::Body(SE_MOON as i32);
const MERC: PartTerm = PartTerm::Body(SE_MERCURY as i32);
const VEN: PartTerm = PartTerm::Body(SE_VENUS as i32);
const MARS: PartTerm = PartTerm::Body(SE_MARS as i32);
const JUP: PartTerm = PartTerm::Body(SE_JUPITER as i32);
const SAT: PartTerm = PartTerm::Body(SE_SATURN as i32);
const URAN: PartTerm = PartTerm::Body(SE_URANUS as i32);
const NEPT: PartTerm = PartTerm::Body(SE_NEPTUNE as i32);
const PLUT: PartTerm = PartTerm::Body(SE_PLUTO as i32);
const CHIR: PartTerm = PartTerm::Body(SE_CHIRON as i32);
const SNODE: PartTerm = PartTerm::Body(SOUTH_NODE_ID);
const FORT: PartTerm = PartTerm::LotFortune;
const SPIR: PartTerm = PartTerm::LotSpirit;
const CUSP2: PartTerm = PartTerm::HouseCusp(2);
const CUSP3: PartTerm = PartTerm::HouseCusp(3);
const CUSP4: PartTerm = PartTerm::HouseCusp(4);
const CUSP5: PartTerm = PartTerm::HouseCusp(5);
const CUSP7: PartTerm = PartTerm::HouseCusp(7);
const CUSP8: PartTerm = PartTerm::HouseCusp(8);
const CUSP9: PartTerm = PartTerm::HouseCusp(9);
const CUSP11: PartTerm = PartTerm::HouseCusp(11);
const CUSP12: PartTerm = PartTerm::HouseCusp(12);
const RUL1: PartTerm = PartTerm::HouseRuler(1);
const RUL2: PartTerm = PartTerm::HouseRuler(2);
const RUL3: PartTerm = PartTerm::HouseRuler(3);
const RUL5: PartTerm = PartTerm::HouseRuler(5);
const RUL9: PartTerm = PartTerm::HouseRuler(9);
const RUL10: PartTerm = PartTerm::HouseRuler(10);
const RUL11: PartTerm = PartTerm::HouseRuler(11);
const RUL12: PartTerm = PartTerm::HouseRuler(12);
const RUL_MOON_H: PartTerm = PartTerm::MoonsHouseRuler;

const DEG_19_ARI: PartTerm = PartTerm::FixedLon(19.0);
const DEG_3_TAU: PartTerm = PartTerm::FixedLon(33.0);
const DEG_10_GEM: PartTerm = PartTerm::FixedLon(70.0);
const DEG_15_CAN: PartTerm = PartTerm::FixedLon(105.0);
const DEG_8_LIB_50: PartTerm = PartTerm::FixedLon(188.0 + 50.0 / 60.0);

pub const ARABIC_PART_CATEGORIES: &[&str] = &[
    "Hermetic",
    "Love & Family",
    "Career & Wealth",
    "Mind & Spirit",
    "Health & Crisis",
    "Travel & Destiny",
    "Tajika Sahams",
    "General",
];

pub static ARABIC_PARTS: &[ArabicPartDef] = &[
    // ── Hermetic Lots (Golden Circle) ────────────────────────────────────────
    def_dn("fortune", "Fortune", "Hermetic", p(ASC, MOON, SUN), p(ASC, SUN, MOON), "ASC + Moon - Sun", "ASC + Sun - Moon"),
    def_dn("spirit", "Spirit", "Hermetic", p(ASC, SUN, MOON), p(ASC, MOON, SUN), "ASC + Sun - Moon", "ASC + Moon - Sun"),
    def_dn("eros_hermetic", "Eros (Hermetic)", "Hermetic", p(ASC, VEN, SPIR), p(ASC, SPIR, VEN), "ASC + Venus - Spirit", "ASC + Spirit - Venus"),
    def_dn("victory_hermetic", "Victory (Hermetic)", "Hermetic", p(ASC, JUP, SPIR), p(ASC, SPIR, JUP), "ASC + Jupiter - Spirit", "ASC + Spirit - Jupiter"),
    def_dn("necessity_hermetic", "Necessity (Hermetic)", "Hermetic", p(ASC, FORT, MERC), p(ASC, MERC, FORT), "ASC + Fortune - Mercury", "ASC + Mercury - Fortune"),
    def_dn("courage_hermetic", "Courage (Hermetic)", "Hermetic", p(ASC, FORT, MARS), p(ASC, MARS, FORT), "ASC + Fortune - Mars", "ASC + Mars - Fortune"),
    def_dn("nemesis_hermetic", "Nemesis (Hermetic)", "Hermetic", p(ASC, FORT, SAT), p(ASC, SAT, FORT), "ASC + Fortune - Saturn", "ASC + Saturn - Fortune"),

    // ── Complete Curated Arabic Parts Catalog ────────────────────────────────
    def_single("ability", "Ability", "Mind & Spirit", p(ASC, MARS, RUL1), "ASC + Mars - Ruler of ASC"),
    def_single("abundance", "Abundance", "Career & Wealth", p(ASC, SUN, MOON), "ASC + Sun - Moon"),
    def_single("accident", "Accident", "Health & Crisis", p(ASC, SAT, MARS), "ASC + Saturn - Mars"),
    def_single("accomplishment", "Accomplishment", "Career & Wealth", p(ASC, SUN, JUP), "ASC + Sun - Jupiter"),
    def_single("action_reasoning", "Action / Reasoning", "Mind & Spirit", p(ASC, MARS, MERC), "ASC + Mars - Mercury"),
    def_single("addiction", "Addiction", "Health & Crisis", p(ASC, SNODE, NEPT), "ASC + South Node - Neptune"),
    def_single("administrators", "Administrators", "Career & Wealth", p(ASC, MARS, MERC), "ASC + Mars - Mercury"),
    def_single("agriculture", "Agriculture", "Career & Wealth", p(ASC, SAT, VEN), "ASC + Saturn - Venus"),
    def_single("allegiance", "Allegiance", "Love & Family", p(ASC, SAT, SUN), "ASC + Saturn - Sun"),
    def_dn("ancestors_relations", "Ancestors / Relations", "Love & Family", p(ASC, MARS, SAT), p(ASC, SAT, MARS), "ASC + Mars - Saturn", "ASC + Saturn - Mars"),
    def_single("ancestral_heritage", "Ancestral Heritage", "Love & Family", p(ASC, MOON, CUSP8), "ASC + Moon - Cusp 8th"),
    def_single("armies", "Armies", "Career & Wealth", p(ASC, SAT, MARS), "ASC + Saturn - Mars"),
    def_single("art", "Art", "Mind & Spirit", p(ASC, VEN, MERC), "ASC + Venus - Mercury"),
    def_single("assassination_1", "Assassination (1)", "Health & Crisis", p(ASC, RUL12, NEPT), "ASC + Ruler 12th - Neptune"),
    def_single("assassination_2", "Assassination (2)", "Health & Crisis", p(MARS, NEPT, URAN), "Mars + Neptune - Uranus"),
    def_single("assurance", "Assurance", "Mind & Spirit", p(ASC, JUP, MERC), "ASC + Jupiter - Mercury"),
    def_single("astrology", "Astrology", "Mind & Spirit", p(ASC, URAN, MERC), "ASC + Uranus - Mercury"),
    def_single("bad_luck", "Bad Luck", "Travel & Destiny", p(ASC, FORT, SPIR), "ASC + Fortune - Spirit"),
    def_single("bankruptcy_1", "Bankruptcy (1)", "Career & Wealth", p(JUP, NEPT, URAN), "Jupiter + Neptune - Uranus"),
    def_single("bankruptcy_2", "Bankruptcy (2)", "Career & Wealth", p(JUP, JUP, URAN), "Jupiter + Jupiter - Uranus"),
    def_single("beauty", "Beauty", "Love & Family", p(ASC, VEN, SUN), "ASC + Venus - Sun"),
    def_single("benefic_change", "Benefic Change", "Travel & Destiny", p(ASC, PLUT, JUP), "ASC + Pluto - Jupiter"),
    def_single("benevolence", "Benevolence", "Mind & Spirit", p(ASC, JUP, PLUT), "ASC + Jupiter - Pluto"),
    def_single("bondage", "Bondage", "Health & Crisis", p(ASC, MOON, SAT), "ASC + Moon - Saturn"),
    def_single("brethren", "Brethren", "Love & Family", p(ASC, JUP, SAT), "ASC + Jupiter - Saturn"),
    def_single("business_partnerships", "Business Partnerships", "Career & Wealth", p(ASC, CUSP7, RUL10), "ASC + Cusp 7th - Ruler 10th"),
    def_single("cancer", "Cancer", "Health & Crisis", p(ASC, NEPT, JUP), "ASC + Neptune - Jupiter"),
    def_single("catastrophe_1", "Catastrophe (1)", "Health & Crisis", p(ASC, URAN, SUN), "ASC + Uranus - Sun"),
    def_single("catastrophe_2", "Catastrophe (2)", "Health & Crisis", p(ASC, URAN, SAT), "ASC + Uranus - Saturn"),
    def_single("caution", "Caution", "Mind & Spirit", p(ASC, NEPT, SAT), "ASC + Neptune - Saturn"),
    def_dn("children", "Children", "Love & Family", p(ASC, SAT, JUP), p(ASC, JUP, SAT), "ASC + Saturn - Jupiter", "ASC + Jupiter - Saturn"),
    def_single("children_female", "Children (Female)", "Love & Family", p(ASC, VEN, MOON), "ASC + Venus - Moon"),
    def_single("children_male", "Children (Male)", "Love & Family", p(ASC, JUP, MOON), "ASC + Jupiter - Moon"),
    def_single("commerce_1", "Commerce (1)", "Career & Wealth", p(ASC, MERC, SUN), "ASC + Mercury - Sun"),
    def_single("commerce_2", "Commerce (2)", "Career & Wealth", p(ASC, MARS, SUN), "ASC + Mars - Sun"),
    def_single("controversy", "Controversy", "General", p(ASC, JUP, MARS), "ASC + Jupiter - Mars"),
    def_single("cooperation", "Cooperation", "Love & Family", p(CUSP7, MOON, SUN), "Cusp 7th + Moon - Sun"),
    def_single("corruptness", "Corruptness", "Health & Crisis", p(ASC, NEPT, VEN), "ASC + Neptune - Venus"),
    def_single("curiosity", "Curiosity", "Mind & Spirit", p(ASC, MOON, MERC), "ASC + Moon - Mercury"),
    def_single("damage", "Damage", "Health & Crisis", p(ASC, NEPT, VEN), "ASC + Neptune - Venus"),
    def_dn("danger_violence_debt", "Danger, Violence, Debt", "Health & Crisis", p(ASC, MERC, SAT), p(ASC, SAT, MERC), "ASC + Mercury - Saturn", "ASC + Saturn - Mercury"),
    def_single("daughters", "Daughters", "Love & Family", p(ASC, VEN, MOON), "ASC + Venus - Moon"),
    def_single("death_delay", "Death / Delay", "Health & Crisis", p(SAT, CUSP8, MOON), "Saturn + Cusp 8th - Moon"),
    def_single("death_brother", "Death (Brother)", "Health & Crisis", p(ASC, MC, SUN), "ASC + MC - Sun"),
    def_dn("death_parents", "Death (Parents)", "Health & Crisis", p(ASC, JUP, SAT), p(ASC, SAT, JUP), "ASC + Jupiter - Saturn", "ASC + Saturn - Jupiter"),
    def_single("death_siblings", "Death (Siblings)", "Health & Crisis", p(ASC, DEG_10_GEM, SUN), "ASC + 10° Gemini - Sun"),
    def_dn("debt", "Debt", "Career & Wealth", p(ASC, MERC, SAT), p(ASC, SAT, MERC), "ASC + Mercury - Saturn", "ASC + Saturn - Mercury"),
    def_single("desire_sexual_attraction", "Desire / Sexual Attraction", "Love & Family", p(ASC, CUSP5, RUL5), "ASC + Cusp 5th - Ruler 5th"),
    def_dn("destiny", "Destiny", "Travel & Destiny", p(MC, SUN, MOON), p(MC, MOON, SUN), "MC + Sun - Moon", "MC + Moon - Sun"),
    def_single("destruction", "Destruction", "Health & Crisis", p(ASC, MARS, SUN), "ASC + Mars - Sun"),
    def_single("discord", "Discord", "General", p(ASC, JUP, MARS), "ASC + Jupiter - Mars"),
    def_single("disease", "Disease", "Health & Crisis", p(ASC, MARS, MERC), "ASC + Mars - Mercury"),
    def_single("divorce_1", "Divorce (1)", "Love & Family", p(ASC, VEN, CUSP7), "ASC + Venus - Cusp 7th"),
    def_single("divorce_2", "Divorce (2)", "Love & Family", p(ASC, CUSP7, SAT), "ASC + Cusp 7th - Saturn"),
    def_single("eccentricity", "Eccentricity", "Mind & Spirit", p(ASC, MERC, URAN), "ASC + Mercury - Uranus"),
    def_single("energy_sex_drive", "Energy / Sex Drive", "Love & Family", p(ASC, PLUT, VEN), "ASC + Pluto - Venus"),
    def_single("expected_birth_1", "Expected Birth (1)", "Love & Family", p(ASC, RUL_MOON_H, MOON), "ASC + Ruler Moon's House - Moon"),
    def_single("expected_birth_2", "Expected Birth (2)", "Love & Family", p(ASC, VEN, MOON), "ASC + Venus - Moon"),
    def_single("faith_trust", "Faith & Trust", "Mind & Spirit", p(ASC, MERC, MOON), "ASC + Mercury - Moon"),
    def_dn("fame", "Fame", "Career & Wealth", p(ASC, JUP, SUN), p(ASC, SUN, JUP), "ASC + Jupiter - Sun", "ASC + Sun - Jupiter"),
    def_single("famous_friends", "Famous Friends", "Love & Family", p(ASC, FORT, SUN), "ASC + Fortune - Sun"),
    def_single("fascination", "Fascination", "Mind & Spirit", p(ASC, VEN, URAN), "ASC + Venus - Uranus"),
    def_single("fate_brotherly_love", "Fate (Brotherly Love)", "Love & Family", p(ASC, SAT, SUN), "ASC + Saturn - Sun"),
    def_single("fate_karma", "Fate (Karma)", "Travel & Destiny", p(ASC, SAT, SUN), "ASC + Saturn - Sun"),
    def_dn("father", "Father", "Love & Family", p(ASC, SAT, SUN), p(ASC, SUN, SAT), "ASC + Saturn - Sun", "ASC + Sun - Saturn"),
    def_single("find_lost_objects", "Find Lost Objects", "General", p(MOON, CUSP4, RUL1), "Moon + Cusp 4th - Ruler of ASC"),
    def_single("fraud", "Fraud", "Health & Crisis", p(ASC, NEPT, SUN), "ASC + Neptune - Sun"),
    def_single("friends_1", "Friends (1)", "Love & Family", p(ASC, MOON, VEN), "ASC + Moon - Venus"),
    def_single("friends_2", "Friends (2)", "Love & Family", p(ASC, MERC, MOON), "ASC + Mercury - Moon"),
    def_single("friends_3", "Friends (3)", "Love & Family", p(ASC, MOON, URAN), "ASC + Moon - Uranus"),
    def_single("frugality_husbandry", "Frugality (Husbandry)", "Career & Wealth", p(ASC, SAT, VEN), "ASC + Saturn - Venus"),
    def_single("genius", "Genius", "Mind & Spirit", p(ASC, SUN, NEPT), "ASC + Sun - Neptune"),
    def_dn("grandparents_1", "Grandparents (1)", "Love & Family", p(ASC, JUP, CUSP2), p(ASC, CUSP2, JUP), "ASC + Jupiter - Cusp 2nd", "ASC + Cusp 2nd - Jupiter"),
    def_dn("grandparents_2", "Grandparents (2)", "Love & Family", p(ASC, SAT, CUSP2), p(ASC, CUSP2, SAT), "ASC + Saturn - Cusp 2nd", "ASC + Cusp 2nd - Saturn"),
    def_single("guidance", "Guidance", "Mind & Spirit", p(ASC, NEPT, URAN), "ASC + Neptune - Uranus"),
    def_single("happiness", "Happiness", "General", p(ASC, URAN, JUP), "ASC + Uranus - Jupiter"),
    def_single("homosexuality", "Same-Sex Eros", "Love & Family", p(ASC, MARS, URAN), "ASC + Mars - Uranus"),
    def_dn("honour", "Honour", "Career & Wealth", p(ASC, DEG_19_ARI, SUN), p(ASC, DEG_3_TAU, MOON), "ASC + 19° Aries - Sun", "ASC + 3° Taurus - Moon"),
    def_single("honourable_acquaintance", "Honourable Acquaintance", "Love & Family", p(ASC, SUN, FORT), "ASC + Sun - Fortune"),
    def_single("hopes_imagination", "Hopes & Imagination", "Mind & Spirit", p(ASC, CUSP11, URAN), "ASC + Cusp 11th - Uranus"),
    def_single("hopes_wishes", "Hopes & Wishes", "General", p(ASC, CUSP11, RUL11), "ASC + Cusp 11th - Ruler 11th"),
    def_single("horsemanship", "Horsemanship", "General", p(ASC, MOON, SAT), "ASC + Moon - Saturn"),
    def_single("identity", "Identity", "Mind & Spirit", p(ASC, SAT, MOON), "ASC + Saturn - Moon"),
    def_single("illusion", "Illusion", "Mind & Spirit", p(ASC, NEPT, MOON), "ASC + Neptune - Moon"),
    def_single("imprisonment_sorrow", "Imprisonment & Sorrow", "Health & Crisis", p(ASC, FORT, NEPT), "ASC + Fortune - Neptune"),
    def_single("increase", "Increase", "Career & Wealth", p(ASC, JUP, SUN), "ASC + Jupiter - Sun"),
    def_single("inheritance_1", "Inheritance (1)", "Career & Wealth", p(ASC, MOON, SAT), "ASC + Moon - Saturn"),
    def_single("inheritance_2", "Inheritance (2)", "Career & Wealth", p(ASC, JUP, VEN), "ASC + Jupiter - Venus"),
    def_single("journeys_air", "Journeys (Air)", "Travel & Destiny", p(ASC, URAN, CUSP9), "ASC + Uranus - Cusp 9th"),
    def_single("journeys_land", "Journeys (Land)", "Travel & Destiny", p(ASC, CUSP9, RUL9), "ASC + Cusp 9th - Ruler 9th"),
    def_dn("journeys_water", "Journeys (Water)", "Travel & Destiny", p(ASC, DEG_15_CAN, SAT), p(ASC, SAT, DEG_15_CAN), "ASC + 15° Cancer - Saturn", "ASC + Saturn - 15° Cancer"),
    def_single("kings_rulers", "Kings / Rulers", "Career & Wealth", p(ASC, MOON, MERC), "ASC + Moon - Mercury"),
    def_dn("knowledge", "Knowledge", "Mind & Spirit", p(ASC, MOON, MERC), p(ASC, MERC, MOON), "ASC + Moon - Mercury", "ASC + Mercury - Moon"),
    def_single("leave_job", "Leave Job", "Career & Wealth", p(SAT, JUP, SUN), "Saturn + Jupiter - Sun"),
    def_single("legal_affairs", "Legal Affairs", "General", p(CUSP9, CUSP3, VEN), "Cusp 9th + Cusp 3rd - Venus"),
    def_dn("life_reincarnation", "Life / Reincarnation", "Mind & Spirit", p(ASC, SAT, JUP), p(ASC, JUP, SAT), "ASC + Saturn - Jupiter", "ASC + Jupiter - Saturn"),
    def_single("loss", "Loss", "Health & Crisis", p(ASC, MOON, CHIR), "ASC + Moon - Chiron"),
    def_single("love", "Love", "Love & Family", p(ASC, VEN, SUN), "ASC + Venus - Sun"),
    def_single("lovers", "Lovers", "Love & Family", p(MARS, VEN, CUSP5), "Mars + Venus - Cusp 5th"),
    def_single("luck", "Luck", "Travel & Destiny", p(ASC, MOON, JUP), "ASC + Moon - Jupiter"),
    def_single("marriage", "Marriage", "Love & Family", p(ASC, CUSP7, VEN), "ASC + Cusp 7th - Venus"),
    def_single("marriage_of_man_1", "Marriage of Man (1)", "Love & Family", p(ASC, VEN, SAT), "ASC + Venus - Saturn"),
    def_dn("marriage_of_man_2", "Marriage of Man (2)", "Love & Family", p(ASC, VEN, SUN), p(ASC, SUN, VEN), "ASC + Venus - Sun", "ASC + Sun - Venus"),
    def_single("marriage_of_woman_1", "Marriage of Woman (1)", "Love & Family", p(ASC, SAT, VEN), "ASC + Saturn - Venus"),
    def_dn("marriage_of_woman_2", "Marriage of Woman (2)", "Love & Family", p(ASC, MARS, MOON), p(ASC, MOON, MARS), "ASC + Mars - Moon", "ASC + Moon - Mars"),
    def_single("merchandise", "Merchandise", "Career & Wealth", p(ASC, FORT, SPIR), "ASC + Fortune - Spirit"),
    def_single("mother_1", "Mother (1)", "Love & Family", p(ASC, MOON, SAT), "ASC + Moon - Saturn"),
    def_dn("mother_2", "Mother (2)", "Love & Family", p(ASC, MOON, VEN), p(ASC, VEN, MOON), "ASC + Moon - Venus", "ASC + Venus - Moon"),
    def_single("organisation", "Organisation", "Career & Wealth", p(ASC, PLUT, SUN), "ASC + Pluto - Sun"),
    def_single("partners", "Partners", "Love & Family", p(ASC, CUSP7, VEN), "ASC + Cusp 7th - Venus"),
    def_single("passion", "Passion", "Love & Family", p(ASC, MARS, SUN), "ASC + Mars - Sun"),
    def_dn("peril", "Peril", "Health & Crisis", p(ASC, CUSP8, SAT), p(ASC, SAT, CUSP8), "ASC + Cusp 8th - Saturn", "ASC + Saturn - Cusp 8th"),
    def_single("peril_dangerous_year", "Peril (Dangerous Year)", "Health & Crisis", p(ASC, VEN, SAT), "ASC + Venus - Saturn"),
    def_single("play", "Play", "General", p(ASC, VEN, MARS), "ASC + Venus - Mars"),
    def_single("possessions", "Possessions", "Career & Wealth", p(ASC, CUSP2, RUL2), "ASC + Cusp 2nd - Ruler 2nd"),
    def_dn("real_estate_investment", "Real Estate (Investment)", "Career & Wealth", p(ASC, JUP, MERC), p(ASC, MERC, JUP), "ASC + Jupiter - Mercury", "ASC + Mercury - Jupiter"),
    def_dn("real_estate_land", "Real Estate (Land)", "Career & Wealth", p(ASC, MOON, SAT), p(ASC, SAT, MOON), "ASC + Moon - Saturn", "ASC + Saturn - Moon"),
    def_single("regrowth", "Regrowth", "General", p(ASC, PLUT, MOON), "ASC + Pluto - Moon"),
    def_single("reputation", "Reputation", "Career & Wealth", p(ASC, FORT, SUN), "ASC + Fortune - Sun"),
    def_single("sacrifice", "Sacrifice", "Mind & Spirit", p(ASC, CHIR, SUN), "ASC + Chiron - Sun"),
    def_single("secret_enemies_1", "Secret Enemies (1)", "Health & Crisis", p(ASC, CUSP12, RUL12), "ASC + Cusp 12th - Ruler 12th"),
    def_single("secret_enemies_2", "Secret Enemies (2)", "Health & Crisis", p(ASC, MOON, SAT), "ASC + Moon - Saturn"),
    def_single("servants", "Servants", "Career & Wealth", p(ASC, MOON, MERC), "ASC + Moon - Mercury"),
    def_single("short_journeys", "Short Journeys", "Travel & Destiny", p(ASC, CUSP3, RUL3), "ASC + Cusp 3rd - Ruler 3rd"),
    def_dn("siblings", "Siblings", "Love & Family", p(ASC, JUP, SAT), p(ASC, SAT, JUP), "ASC + Jupiter - Saturn", "ASC + Saturn - Jupiter"),
    def_single("sickness", "Sickness", "Health & Crisis", p(ASC, MARS, SAT), "ASC + Mars - Saturn"),
    def_dn("son_in_laws", "Son-in-Laws", "Love & Family", p(ASC, VEN, SAT), p(ASC, SAT, VEN), "ASC + Venus - Saturn", "ASC + Saturn - Venus"),
    def_single("sons", "Sons", "Love & Family", p(CUSP4, MOON, SUN), "Cusp 4th + Moon - Sun"),
    def_dn("success", "Success", "Career & Wealth", p(ASC, JUP, FORT), p(ASC, FORT, JUP), "ASC + Jupiter - Fortune", "ASC + Fortune - Jupiter"),
    def_single("success_investment", "Success (Investment)", "Career & Wealth", p(ASC, VEN, SAT), "ASC + Venus - Saturn"),
    def_single("sudden_advancement", "Sudden Advancement", "Travel & Destiny", p(ASC, FORT, SAT), "ASC + Fortune - Saturn"),
    def_single("suicide_1", "Crisis / Despair (1)", "Health & Crisis", p(ASC, CUSP8, NEPT), "ASC + Cusp 8th - Neptune"),
    def_single("suicide_2", "Crisis / Despair (2)", "Health & Crisis", p(ASC, JUP, NEPT), "ASC + Jupiter - Neptune"),
    def_dn("surgery", "Surgery", "Health & Crisis", p(ASC, SAT, MARS), p(ASC, MARS, SAT), "ASC + Saturn - Mars", "ASC + Mars - Saturn"),
    def_single("torture", "Torture / Hardship", "Health & Crisis", p(MC, SAT, SUN), "MC + Saturn - Sun"),
    def_single("tragedy", "Tragedy", "Health & Crisis", p(ASC, SAT, SUN), "ASC + Saturn - Sun"),
    def_single("travels_by_air", "Travels by Air", "Travel & Destiny", p(ASC, CUSP9, URAN), "ASC + Cusp 9th - Uranus"),
    def_single("travels_by_water", "Travels by Water", "Travel & Destiny", p(ASC, DEG_15_CAN, SAT), "ASC + 15° Cancer - Saturn"),
    def_single("travels_long", "Travels (Long)", "Travel & Destiny", p(ASC, CUSP9, RUL9), "ASC + Cusp 9th - Ruler 9th"),
    def_single("travels_short", "Travels (Short)", "Travel & Destiny", p(ASC, CUSP3, MERC), "ASC + Cusp 3rd - Mercury"),
    def_single("treachery", "Treachery", "Health & Crisis", p(ASC, NEPT, SUN), "ASC + Neptune - Sun"),
    def_single("understanding", "Understanding", "Mind & Spirit", p(ASC, MARS, MERC), "ASC + Mars - Mercury"),
    def_single("unusual_events", "Unusual Events", "Travel & Destiny", p(ASC, URAN, MOON), "ASC + Uranus - Moon"),
    def_dn("victory", "Victory", "Travel & Destiny", p(ASC, JUP, SPIR), p(ASC, SPIR, JUP), "ASC + Jupiter - Spirit", "ASC + Spirit - Jupiter"),
    def_single("vocation", "Vocation", "Career & Wealth", p(MC, MOON, SUN), "MC + Moon - Sun"),
    def_single("weddings_legal_contracts", "Weddings & Legal Contracts", "Love & Family", p(CUSP9, CUSP3, VEN), "Cusp 9th + Cusp 3rd - Venus"),
    def_single("widowhood", "Widowhood", "Love & Family", p(ASC, DEG_8_LIB_50, NEPT), "ASC + 8°50' Libra - Neptune"),
    // ── 36 Tajika Nilakanthi Sahams (Varshaphala Sensitive Points) ───────────
    def_dn("saham_punya", "Punya Saham", "Tajika Sahams", p(ASC, MOON, SUN), p(ASC, SUN, MOON), "ASC + Moon - Sun", "ASC + Sun - Moon"),
    def_dn("saham_vidya", "Vidya Saham", "Tajika Sahams", p(ASC, SUN, MOON), p(ASC, MOON, SUN), "ASC + Sun - Moon", "ASC + Moon - Sun"),
    def_dn("saham_yasas", "Yasas Saham", "Tajika Sahams", p(ASC, JUP, FORT), p(ASC, FORT, JUP), "ASC + Jupiter - Punya", "ASC + Punya - Jupiter"),
    def_single("saham_mitra", "Mitra Saham", "Tajika Sahams", p(ASC, JUP, FORT), "ASC + Jupiter - Punya"),
    def_dn("saham_mahatmya", "Mahatmya Saham", "Tajika Sahams", p(ASC, MARS, FORT), p(ASC, FORT, MARS), "ASC + Mars - Punya", "ASC + Punya - Mars"),
    def_single("saham_asha", "Asha Saham", "Tajika Sahams", p(ASC, SAT, MARS), "ASC + Saturn - Mars"),
    def_dn("saham_samartha", "Samartha Saham", "Tajika Sahams", p(ASC, MARS, RUL1), p(ASC, RUL1, MARS), "ASC + Mars - 1L", "ASC + 1L - Mars"),
    def_single("saham_bhratri", "Bhratri Saham", "Tajika Sahams", p(ASC, JUP, SAT), "ASC + Jupiter - Saturn"),
    def_dn("saham_gaurava", "Gaurava Saham", "Tajika Sahams", p(ASC, JUP, MOON), p(ASC, SUN, JUP), "ASC + Jupiter - Moon", "ASC + Sun - Jupiter"),
    def_dn("saham_pitri", "Pitri Saham", "Tajika Sahams", p(ASC, SAT, SUN), p(ASC, SUN, SAT), "ASC + Saturn - Sun", "ASC + Sun - Saturn"),
    def_dn("saham_rajya", "Rajya Saham", "Tajika Sahams", p(ASC, SAT, SUN), p(ASC, SUN, SAT), "ASC + Saturn - Sun", "ASC + Sun - Saturn"),
    def_dn("saham_matri", "Matri Saham", "Tajika Sahams", p(ASC, MOON, VEN), p(ASC, VEN, MOON), "ASC + Moon - Venus", "ASC + Venus - Moon"),
    def_single("saham_putra", "Putra Saham", "Tajika Sahams", p(ASC, JUP, MOON), "ASC + Jupiter - Moon"),
    def_single("saham_jiva", "Jiva Saham", "Tajika Sahams", p(ASC, SAT, JUP), "ASC + Saturn - Jupiter"),
    def_dn("saham_karma", "Karma Saham", "Tajika Sahams", p(ASC, MARS, MERC), p(ASC, MERC, MARS), "ASC + Mars - Mercury", "ASC + Mercury - Mars"),
    def_dn("saham_roga", "Roga Saham", "Tajika Sahams", p(ASC, ASC, MOON), p(ASC, SAT, MOON), "ASC + ASC - Moon", "ASC + Saturn - Moon"),
    def_single("saham_kali", "Kali Saham", "Tajika Sahams", p(ASC, JUP, MARS), "ASC + Jupiter - Mars"),
    def_dn("saham_shastra", "Shastra Saham", "Tajika Sahams", p(ASC, JUP, SAT), p(ASC, SAT, JUP), "ASC + Jupiter - Saturn", "ASC + Saturn - Jupiter"),
    def_single("saham_bandhu", "Bandhu Saham", "Tajika Sahams", p(ASC, MERC, MOON), "ASC + Mercury - Moon"),
    def_single("saham_mrityu", "Mrityu Saham", "Tajika Sahams", p(ASC, CUSP8, MOON), "ASC + 8th - Moon"),
    def_single("saham_paradesa", "Paradesa Saham", "Tajika Sahams", p(ASC, CUSP9, RUL9), "ASC + 9th - 9L"),
    def_single("saham_artha", "Artha Saham", "Tajika Sahams", p(ASC, CUSP2, RUL2), "ASC + 2nd - 2L"),
    def_single("saham_paradara", "Paradara Saham", "Tajika Sahams", p(ASC, VEN, SUN), "ASC + Venus - Sun"),
    def_single("saham_vanik", "Vanik Saham", "Tajika Sahams", p(ASC, MERC, MOON), "ASC + Mercury - Moon"),
    def_dn("saham_karyasiddhi", "Karyasiddhi Saham", "Tajika Sahams", p(ASC, SAT, SUN), p(ASC, SAT, MOON), "ASC + Saturn - Sun", "ASC + Saturn - Moon"),
    def_single("saham_vivaha", "Vivaha Saham", "Tajika Sahams", p(ASC, VEN, SAT), "ASC + Venus - Saturn"),
    def_single("saham_santapa", "Santapa Saham", "Tajika Sahams", p(ASC, SAT, MOON), "ASC + Saturn - Moon"),
    def_single("saham_shraddha", "Shraddha Saham", "Tajika Sahams", p(ASC, VEN, MARS), "ASC + Venus - Mars"),
    def_single("saham_preeti", "Preeti Saham", "Tajika Sahams", p(ASC, VEN, FORT), "ASC + Venus - Punya"),
    def_single("saham_jadya", "Jadya Saham", "Tajika Sahams", p(ASC, MARS, SAT), "ASC + Mars - Saturn"),
    def_single("saham_vyapara", "Vyapara Saham", "Tajika Sahams", p(ASC, MARS, SAT), "ASC + Mars - Saturn"),
    def_dn("saham_shatru", "Shatru Saham", "Tajika Sahams", p(ASC, MARS, SAT), p(ASC, SAT, MARS), "ASC + Mars - Saturn", "ASC + Saturn - Mars"),
    def_single("saham_jalapatana", "Jalapatana Saham", "Tajika Sahams", p(ASC, DEG_15_CAN, SAT), "ASC + 15° Cancer - Saturn"),
    def_single("saham_bandhana", "Bandhana Saham", "Tajika Sahams", p(ASC, SAT, FORT), "ASC + Saturn - Punya"),
    def_single("saham_apamanyu", "Apamanyu Saham", "Tajika Sahams", p(ASC, CUSP8, MARS), "ASC + 8th - Mars"),
    def_single("saham_labha", "Labha Saham", "Tajika Sahams", p(ASC, CUSP11, RUL11), "ASC + 11th - 11L"),
];

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArabicPartCatalogEntry {
    pub id: String,
    pub name: String,
    pub category: String,
    pub formula_day_text: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub formula_night_text: Option<String>,
    pub reverses_at_night: bool,
    pub is_traditional: bool,
    pub requires_houses: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzedArabicPart {
    pub id: String,
    pub name: String,
    pub category: String,
    pub formula_summary: String,
    pub reverses_at_night: bool,
    pub is_traditional: bool,
    pub lon: f64,
    pub sign_index: u8,
    pub sign_name: String,
    pub deg: u8,
    pub min: u8,
    pub sec: u8,
    pub house: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ArabicPartsResult {
    pub jd_ut: f64,
    pub zodiac_mode: String,
    pub is_day_chart: bool,
    pub polarity_applied: String,
    pub effective_day_formula: bool,
    pub total_catalog_count: usize,
    pub parts: Vec<AnalyzedArabicPart>,
}

pub fn traditional_domicile_ruler_id(sign: Sign) -> i32 {
    match sign {
        Sign::Aries | Sign::Scorpio => SE_MARS as i32,
        Sign::Taurus | Sign::Libra => SE_VENUS as i32,
        Sign::Gemini | Sign::Virgo => SE_MERCURY as i32,
        Sign::Cancer => SE_MOON as i32,
        Sign::Leo => SE_SUN as i32,
        Sign::Sagittarius | Sign::Pisces => SE_JUPITER as i32,
        Sign::Capricorn | Sign::Aquarius => SE_SATURN as i32,
    }
}

fn matches_catalog_filters(
    def: &ArabicPartDef,
    query: Option<&str>,
    category: Option<&str>,
    traditional_only: bool,
    include_ids: &[String],
) -> bool {
    if !include_ids.is_empty()
        && !include_ids
            .iter()
            .any(|id| id.eq_ignore_ascii_case(def.id) || id.eq_ignore_ascii_case(def.name))
    {
        return false;
    }
    if traditional_only && !def.is_traditional {
        return false;
    }
    if let Some(cat) = category.map(str::trim).filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("all")) {
        if !def.category.eq_ignore_ascii_case(cat) {
            return false;
        }
    }
    if let Some(q) = query.map(str::trim).filter(|s| !s.is_empty()) {
        let ql = q.to_ascii_lowercase();
        let in_name = def.name.to_ascii_lowercase().contains(&ql);
        let in_id = def.id.to_ascii_lowercase().contains(&ql);
        let in_cat = def.category.to_ascii_lowercase().contains(&ql);
        let in_day = def.formula_day_text.to_ascii_lowercase().contains(&ql);
        let in_night = def
            .formula_night_text
            .is_some_and(|t| t.to_ascii_lowercase().contains(&ql));
        if !(in_name || in_id || in_cat || in_day || in_night) {
            return false;
        }
    }
    true
}

pub fn list_arabic_parts_catalog(
    query: Option<&str>,
    category: Option<&str>,
    traditional_only: bool,
) -> Vec<ArabicPartCatalogEntry> {
    ARABIC_PARTS
        .iter()
        .filter(|def| matches_catalog_filters(def, query, category, traditional_only, &[]))
        .map(|def| ArabicPartCatalogEntry {
            id: def.id.to_string(),
            name: def.name.to_string(),
            category: def.category.to_string(),
            formula_day_text: def.formula_day_text.to_string(),
            formula_night_text: def.formula_night_text.map(str::to_string),
            reverses_at_night: def.night_formula.is_some(),
            is_traditional: def.is_traditional,
            requires_houses: def.requires_houses,
        })
        .collect()
}

fn required_arabic_parts_body_ids() -> &'static [i32] {
    &[
        SE_SUN as i32,
        SE_MOON as i32,
        SE_MERCURY as i32,
        SE_VENUS as i32,
        SE_MARS as i32,
        SE_JUPITER as i32,
        SE_SATURN as i32,
        SE_URANUS as i32,
        SE_NEPTUNE as i32,
        SE_PLUTO as i32,
        SE_CHIRON as i32,
        SOUTH_NODE_ID,
    ]
}

struct PartEvalCtx<'a> {
    asc: f64,
    mc: f64,
    dsc: f64,
    ic: f64,
    cusps_arr: &'a [f64; 13],
    hsys_char: char,
    body_lons: &'a HashMap<i32, f64>,
    fortune_lon: Option<f64>,
    spirit_lon: Option<f64>,
}

impl PartEvalCtx<'_> {
    fn resolve_term(&self, term: PartTerm) -> Option<f64> {
        match term {
            PartTerm::Asc => Some(self.asc),
            PartTerm::Mc => Some(self.mc),
            PartTerm::Dsc => Some(self.dsc),
            PartTerm::Ic => Some(self.ic),
            PartTerm::HouseCusp(h) => self.cusps_arr.get(h as usize).copied(),
            PartTerm::HouseRuler(h) => {
                let cusp_lon = *self.cusps_arr.get(h as usize)?;
                let ruler_id = traditional_domicile_ruler_id(ZodiacPosition::from_lon(cusp_lon).sign);
                self.body_lons.get(&ruler_id).copied()
            }
            PartTerm::MoonsHouseRuler => {
                let moon_lon = *self.body_lons.get(&(SE_MOON as i32))?;
                let house_num = house_for_longitude(moon_lon, self.hsys_char, self.asc, self.cusps_arr);
                let cusp_lon = *self.cusps_arr.get(house_num as usize)?;
                let ruler_id = traditional_domicile_ruler_id(ZodiacPosition::from_lon(cusp_lon).sign);
                self.body_lons.get(&ruler_id).copied()
            }
            PartTerm::Body(id) => self.body_lons.get(&id).copied(),
            PartTerm::FixedLon(deg) => Some(deg.rem_euclid(360.0)),
            PartTerm::LotFortune => self.fortune_lon,
            PartTerm::LotSpirit => self.spirit_lon,
        }
    }

    fn eval_formula(&self, formula: PartFormula) -> Option<f64> {
        let a = self.resolve_term(formula.add_a)?;
        let b = self.resolve_term(formula.add_b)?;
        let c = self.resolve_term(formula.sub_c)?;
        Some((a + b - c).rem_euclid(360.0))
    }
}

fn select_formula(def: &ArabicPartDef, day_formula: bool) -> (PartFormula, &'static str) {
    if !day_formula && let Some(nf) = def.night_formula {
        (nf, def.formula_night_text.unwrap_or(def.formula_day_text))
    } else {
        (def.day_formula, def.formula_day_text)
    }
}

#[allow(clippy::too_many_arguments)]
pub fn compute_arabic_parts(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    sidereal_ayanamsa: Option<i32>,
    sidereal_config: Option<&SiderealConfig>,
    options: Option<&DefaultChartSettings>,
    query: Option<&str>,
    category: Option<&str>,
    traditional_only: bool,
    lot_polarity_mode: Option<&str>,
    include_ids: &[String],
) -> Result<ArabicPartsResult, String> {
    let analysis = compute_full_chart_analysis_with_options(
        jd_ut,
        lat,
        lon,
        hsys,
        sidereal_ayanamsa,
        sidereal_config,
        required_arabic_parts_body_ids(),
        options,
    )?;

    let mut cusps_arr = [0.0f64; 13];
    for (idx, val) in analysis.cusps.iter().enumerate().take(13) {
        cusps_arr[idx] = *val;
    }
    let hsys_char = analysis
        .hsys
        .chars()
        .next()
        .unwrap_or('W')
        .to_ascii_uppercase();

    let mut body_lons: HashMap<i32, f64> = HashMap::with_capacity(analysis.planets.len());
    for p in &analysis.planets {
        body_lons.insert(p.id, p.lon);
    }

    let polarity_applied = lot_polarity_mode
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| matches!(s.as_str(), "day_night" | "always_day" | "always_night"))
        .or_else(|| options.map(|o| o.sanitized_lot_polarity_mode()))
        .unwrap_or_else(|| "day_night".to_string());

    let effective_day_formula = match polarity_applied.as_str() {
        "always_day" => true,
        "always_night" => false,
        _ => analysis.is_day_chart,
    };

    // Precompute Fortune & Spirit first because other parts reference them as terms.
    let mut ctx = PartEvalCtx {
        asc: analysis.asc,
        mc: analysis.mc,
        dsc: analysis.dsc,
        ic: analysis.ic,
        cusps_arr: &cusps_arr,
        hsys_char,
        body_lons: &body_lons,
        fortune_lon: None,
        spirit_lon: None,
    };
    let (fortune_formula, _) = select_formula(&ARABIC_PARTS[0], effective_day_formula);
    let (spirit_formula, _) = select_formula(&ARABIC_PARTS[1], effective_day_formula);
    ctx.fortune_lon = ctx.eval_formula(fortune_formula);
    ctx.spirit_lon = ctx.eval_formula(spirit_formula);

    let mut parts = Vec::new();
    for def in ARABIC_PARTS {
        if !matches_catalog_filters(def, query, category, traditional_only, include_ids) {
            continue;
        }
        let (formula, formula_summary_str) = select_formula(def, effective_day_formula);
        let formula_summary = formula_summary_str.to_string();

        let Some(part_lon) = ctx.eval_formula(formula) else {
            continue;
        };
        let zp = ZodiacPosition::from_lon(part_lon);
        let house = house_for_longitude(part_lon, hsys_char, analysis.asc, &cusps_arr);
        parts.push(AnalyzedArabicPart {
            id: def.id.to_string(),
            name: def.name.to_string(),
            category: def.category.to_string(),
            formula_summary,
            reverses_at_night: def.night_formula.is_some(),
            is_traditional: def.is_traditional,
            lon: zp.total_degrees,
            sign_index: zp.sign as u8,
            sign_name: format!("{:?}", zp.sign),
            deg: zp.degrees,
            min: zp.minutes,
            sec: zp.seconds,
            house,
        });
    }

    Ok(ArabicPartsResult {
        jd_ut,
        zodiac_mode: analysis.zodiac_mode,
        is_day_chart: analysis.is_day_chart,
        polarity_applied,
        effective_day_formula,
        total_catalog_count: ARABIC_PARTS.len(),
        parts,
    })
}

trait ChartSettingsPolarityExt {
    fn sanitized_lot_polarity_mode(&self) -> String;
}

impl ChartSettingsPolarityExt for DefaultChartSettings {
    fn sanitized_lot_polarity_mode(&self) -> String {
        let s = self.lot_polarity_mode.trim().to_ascii_lowercase();
        if matches!(s.as_str(), "day_night" | "always_day" | "always_night") {
            s
        } else {
            "day_night".to_string()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::analysis::compute_full_chart_analysis;

    #[test]
    fn catalog_covers_all_parts_and_filters_cleanly() {
        assert!(
            ARABIC_PARTS.len() >= 145,
            "expected >= 145 Arabic Parts, found {}",
            ARABIC_PARTS.len()
        );
        let trad = list_arabic_parts_catalog(None, None, true);
        let all = list_arabic_parts_catalog(None, None, false);
        assert!(trad.len() < all.len());
        assert!(trad.iter().all(|p| p.is_traditional));

        let travel = list_arabic_parts_catalog(None, Some("Travel & Destiny"), false);
        assert!(travel.iter().any(|p| p.id == "journeys_water"));
        assert!(travel.iter().all(|p| p.category == "Travel & Destiny"));
    }

    #[test]
    fn fortune_and_spirit_match_hermetic_lots_with_day_night_polarity() {
        // Day & night test epochs at NYC (lat 40.7128, lon -74.0060)
        for jd in [2451545.25, 2451545.75] {
            let analysis =
                compute_full_chart_analysis(jd, 40.7128, -74.0060, "W", None, &[])
                    .expect("full chart");
            let res = compute_arabic_parts(
                jd,
                40.7128,
                -74.0060,
                "W",
                None,
                None,
                None,
                None,
                None,
                false,
                Some("day_night"),
                &[],
            )
            .expect("arabic parts");

            let lot_f = analysis
                .lots
                .iter()
                .find(|l| l.name == "Fortune")
                .expect("Fortune lot");
            let part_f = res
                .parts
                .iter()
                .find(|p| p.id == "fortune")
                .expect("Fortune part");
            assert!(
                (lot_f.lon - part_f.lon).abs() < 1e-6,
                "Fortune mismatch: lot={} part={}",
                lot_f.lon,
                part_f.lon
            );

            let lot_s = analysis
                .lots
                .iter()
                .find(|l| l.name == "Spirit")
                .expect("Spirit lot");
            let part_s = res
                .parts
                .iter()
                .find(|p| p.id == "spirit")
                .expect("Spirit part");
            assert!(
                (lot_s.lon - part_s.lon).abs() < 1e-6,
                "Spirit mismatch: lot={} part={}",
                lot_s.lon,
                part_s.lon
            );

            let eros_l = analysis
                .lots
                .iter()
                .find(|l| l.name == "Eros")
                .expect("Eros lot");
            let eros_p = res
                .parts
                .iter()
                .find(|p| p.id == "eros_hermetic")
                .expect("Eros part");
            assert!((eros_l.lon - eros_p.lon).abs() < 1e-6);
        }
    }

    #[test]
    fn cusp_ruler_fixed_degree_and_dependent_lots_resolve() {
        let res = compute_arabic_parts(
            2451545.25,
            40.7128,
            -74.0060,
            "P",
            None,
            None,
            None,
            None,
            None,
            false,
            Some("always_day"),
            &[],
        )
        .expect("compute parts");

        for req_id in [
            "ability",
            "expected_birth_1",
            "death_siblings",
            "honour",
            "journeys_water",
            "widowhood",
            "success",
            "famous_friends",
            "assassination_2",
            "loss",
        ] {
            let found = res
                .parts
                .iter()
                .find(|p| p.id == req_id)
                .unwrap_or_else(|| panic!("missing resolved part '{req_id}'"));
            assert!(found.lon >= 0.0 && found.lon < 360.0);
            assert!((1..=12).contains(&found.house));
        }

        let day_res = compute_arabic_parts(
            2451545.25,
            40.7128,
            -74.0060,
            "W",
            None,
            None,
            None,
            Some("Father"),
            None,
            true,
            Some("always_day"),
            &[],
        )
        .expect("father day");
        let night_res = compute_arabic_parts(
            2451545.25,
            40.7128,
            -74.0060,
            "W",
            None,
            None,
            None,
            Some("Father"),
            None,
            true,
            Some("always_night"),
            &[],
        )
        .expect("father night");
        assert_eq!(day_res.parts.len(), 1);
        assert_eq!(day_res.parts[0].formula_summary, "ASC + Saturn - Sun");
        assert_eq!(night_res.parts[0].formula_summary, "ASC + Sun - Saturn");
    }
}
