use serde::{Deserialize, Serialize};

pub const SIGN_NAMES: [&str; 12] = [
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

pub const SIGN_ABBR: [&str; 12] = [
    "ARI", "TAU", "GEM", "CAN", "LEO", "VIR", "LIB", "SCO", "SAG", "CAP", "AQU", "PIS",
];

pub const SIGN_ABBR_TITLE: [&str; 12] = [
    "Ari", "Tau", "Gem", "Can", "Leo", "Vir", "Lib", "Sco", "Sag", "Cap", "Aqu", "Pis",
];

pub const NAKSHATRA_NAMES: [&str; 27] = [
    "Ashwini",
    "Bharani",
    "Krittika",
    "Rohini",
    "Mrigashira",
    "Ardra",
    "Punarvasu",
    "Pushya",
    "Ashlesha",
    "Magha",
    "Purva Phalguni",
    "Uttara Phalguni",
    "Hasta",
    "Chitra",
    "Swati",
    "Vishakha",
    "Anuradha",
    "Jyeshtha",
    "Mula",
    "Purva Ashadha",
    "Uttara Ashadha",
    "Shravana",
    "Dhanishta",
    "Shatabhisha",
    "Purva Bhadrapada",
    "Uttara Bhadrapada",
    "Revati",
];

/// Sign index 0..12 (Aries = 0) for an ecliptic longitude in degrees.
#[inline]
pub fn sign_of(lon: f64) -> usize {
    ((laminar_one::geom::mod_360(lon) / 30.0).floor() as usize) % 12
}

#[inline]
pub fn sign_name(idx: usize) -> &'static str {
    SIGN_NAMES[idx % 12]
}

#[inline]
pub fn sign_abbr(idx: usize) -> &'static str {
    SIGN_ABBR[idx % 12]
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Sign {
    Aries = 0,
    Taurus = 1,
    Gemini = 2,
    Cancer = 3,
    Leo = 4,
    Virgo = 5,
    Libra = 6,
    Scorpio = 7,
    Sagittarius = 8,
    Capricorn = 9,
    Aquarius = 10,
    Pisces = 11,
}

impl Sign {
    pub fn from_index(i: usize) -> Sign {
        match i % 12 {
            0 => Sign::Aries,
            1 => Sign::Taurus,
            2 => Sign::Gemini,
            3 => Sign::Cancer,
            4 => Sign::Leo,
            5 => Sign::Virgo,
            6 => Sign::Libra,
            7 => Sign::Scorpio,
            8 => Sign::Sagittarius,
            9 => Sign::Capricorn,
            10 => Sign::Aquarius,
            11 => Sign::Pisces,
            _ => unreachable!(),
        }
    }

    pub fn next(self) -> Sign {
        Self::from_index(self as usize + 1)
    }

    pub fn abbr_title(self) -> &'static str {
        SIGN_ABBR_TITLE[self as usize % 12]
    }

    /// Inverse of the `{:?}`/serde name used everywhere signs are sent over
    /// the wire (e.g. `"Cancer"`). Returns `None` for anything else.
    pub fn from_name(name: &str) -> Option<Sign> {
        Some(match name {
            "Aries" => Sign::Aries,
            "Taurus" => Sign::Taurus,
            "Gemini" => Sign::Gemini,
            "Cancer" => Sign::Cancer,
            "Leo" => Sign::Leo,
            "Virgo" => Sign::Virgo,
            "Libra" => Sign::Libra,
            "Scorpio" => Sign::Scorpio,
            "Sagittarius" => Sign::Sagittarius,
            "Capricorn" => Sign::Capricorn,
            "Aquarius" => Sign::Aquarius,
            "Pisces" => Sign::Pisces,
            _ => return None,
        })
    }

    pub fn element(&self) -> Element {
        match self {
            Sign::Aries | Sign::Leo | Sign::Sagittarius => Element::Fire,
            Sign::Taurus | Sign::Virgo | Sign::Capricorn => Element::Earth,
            Sign::Gemini | Sign::Libra | Sign::Aquarius => Element::Air,
            Sign::Cancer | Sign::Scorpio | Sign::Pisces => Element::Water,
        }
    }

    pub fn quality(&self) -> Quality {
        match self {
            Sign::Aries | Sign::Cancer | Sign::Libra | Sign::Capricorn => Quality::Cardinal,
            Sign::Taurus | Sign::Leo | Sign::Scorpio | Sign::Aquarius => Quality::Fixed,
            Sign::Gemini | Sign::Virgo | Sign::Sagittarius | Sign::Pisces => Quality::Mutable,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Element {
    Fire,
    Earth,
    Air,
    Water,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Quality {
    Cardinal,
    Fixed,
    Mutable,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ZodiacPosition {
    pub total_degrees: f64,
    pub sign: Sign,
    pub degrees: u8,
    pub minutes: u8,
    pub seconds: u8,
}

impl ZodiacPosition {
    pub fn from_lon(lon: f64) -> Self {
        let angle = laminar_one::geom::AngleDeg::new(lon);
        let sign_idx = angle.sign_index() as usize;
        let sign = Sign::from_index(sign_idx);
        let (degrees, minutes, seconds) = angle.dms();
        Self {
            total_degrees: angle.deg,
            sign,
            degrees,
            minutes,
            seconds,
        }
    }
}
