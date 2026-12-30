//! Parashari Jyotish computational subsystem (Vargas, Shadbala, Ashtakavarga, Yogas, Nakshatra Adv).
//!
//! Operates strictly downstream of Sidereal ecliptic positions (`laminar_one::sidereal`)
//! over the 7 classical grahas (`Sun..Saturn`) and Lunar Nodes (`Rahu`/`Ketu`), keeping
//! Jaimini rules strictly isolated inside `crate::jaimini`.

pub mod ashtakavarga;
pub mod gandanta;
pub mod nakshatra_adv;
pub mod nakshatras;
pub mod shadbala;
pub mod sudarshana;
pub mod varga;
pub mod varga_transits;
pub mod yogas;

use laminar_one::bindings::{SE_JUPITER, SE_MARS, SE_MERCURY, SE_MOON, SE_SATURN, SE_SUN, SE_VENUS};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[repr(u8)]
pub enum Graha {
    Sun = 0,
    Moon = 1,
    Mars = 2,
    Mercury = 3,
    Jupiter = 4,
    Venus = 5,
    Saturn = 6,
}

impl Graha {
    pub const ALL: [Graha; 7] = [
        Graha::Sun,
        Graha::Moon,
        Graha::Mars,
        Graha::Mercury,
        Graha::Jupiter,
        Graha::Venus,
        Graha::Saturn,
    ];

    #[inline]
    pub const fn idx(self) -> usize {
        self as usize
    }

    #[inline]
    pub const fn body_id(self) -> i32 {
        match self {
            Graha::Sun => SE_SUN as i32,
            Graha::Moon => SE_MOON as i32,
            Graha::Mars => SE_MARS as i32,
            Graha::Mercury => SE_MERCURY as i32,
            Graha::Jupiter => SE_JUPITER as i32,
            Graha::Venus => SE_VENUS as i32,
            Graha::Saturn => SE_SATURN as i32,
        }
    }

    pub fn from_preset_id(id: i32) -> Option<Self> {
        Self::ALL.into_iter().find(|g| g.body_id() == id)
    }

    pub const fn name(self) -> &'static str {
        match self {
            Graha::Sun => "Sun",
            Graha::Moon => "Moon",
            Graha::Mars => "Mars",
            Graha::Mercury => "Mercury",
            Graha::Jupiter => "Jupiter",
            Graha::Venus => "Venus",
            Graha::Saturn => "Saturn",
        }
    }

    pub const fn sign_lord(sign_idx: usize) -> Self {
        match sign_idx % 12 {
            0 | 7 => Graha::Mars,
            1 | 6 => Graha::Venus,
            2 | 5 => Graha::Mercury,
            3 => Graha::Moon,
            4 => Graha::Sun,
            8 | 11 => Graha::Jupiter,
            _ => Graha::Saturn,
        }
    }

    pub const fn owns_sign(self, sign_idx: usize) -> bool {
        Self::sign_lord(sign_idx) as u8 == self as u8
    }

    pub const fn exaltation_deg(self) -> f64 {
        match self {
            Graha::Sun => 10.0,
            Graha::Moon => 33.0,
            Graha::Mars => 298.0,
            Graha::Mercury => 165.0,
            Graha::Jupiter => 95.0,
            Graha::Venus => 357.0,
            Graha::Saturn => 200.0,
        }
    }

    pub const fn debilitation_deg(self) -> f64 {
        match self {
            Graha::Sun => 190.0,
            Graha::Moon => 213.0,
            Graha::Mars => 118.0,
            Graha::Mercury => 345.0,
            Graha::Jupiter => 275.0,
            Graha::Venus => 177.0,
            Graha::Saturn => 20.0,
        }
    }

    #[inline]
    pub const fn exalt_sign(self) -> usize {
        (self.exaltation_deg() / 30.0) as usize
    }

    #[inline]
    pub const fn debil_sign(self) -> usize {
        (self.debilitation_deg() / 30.0) as usize
    }

    pub fn is_moolatrikona_d1(self, lon_deg: f64) -> bool {
        let norm = laminar_one::geom::mod_360(lon_deg);
        let s = ((norm / 30.0).floor() as usize) % 12;
        let d = norm % 30.0;
        match self {
            Graha::Sun => s == 4 && d < 20.0,
            Graha::Moon => s == 1 && d >= 3.0,
            Graha::Mars => s == 0 && d < 12.0,
            Graha::Mercury => s == 5 && (15.0..20.0).contains(&d),
            Graha::Jupiter => s == 8 && d < 10.0,
            Graha::Venus => s == 6 && d < 15.0,
            Graha::Saturn => s == 10 && d < 20.0,
        }
    }

    pub const fn naisargika_maitri(self, other: Self) -> i8 {
        // BPHS Ch. 3.55: +1 Friend, 0 Neutral, -1 Enemy (self ignored)
        const MATRIX: [[i8; 7]; 7] = [
            // Su, Mo, Ma, Me, Ju, Ve, Sa
            [0, 1, 1, 0, 1, -1, -1],   // Sun
            [1, 0, 0, 1, 0, 0, 0],     // Moon
            [1, 1, 0, -1, 1, 0, 0],    // Mars
            [1, -1, 0, 0, 0, 1, 0],    // Mercury
            [1, 1, 1, -1, 0, -1, 0],   // Jupiter
            [-1, -1, 0, 1, 0, 0, 1],   // Venus
            [-1, -1, -1, 1, 0, 1, 0],  // Saturn
        ];
        MATRIX[self.idx()][other.idx()]
    }

    /// Tatkalika (Temporary) Friendship in D1 Rashi: signs {2,3,4,10,11,12} -> +1 else -1.
    pub fn tatkalika_maitri(self_sign: usize, other_sign: usize) -> i8 {
        let bhava = ((other_sign as i32 - self_sign as i32).rem_euclid(12)) + 1;
        match bhava {
            2 | 3 | 4 | 10 | 11 | 12 => 1,
            _ => -1,
        }
    }

    /// Combined Panchadha Maitri index (-2..=+2).
    pub fn panchadha_score(self, other: Self, d1_signs: &[usize; 7]) -> i8 {
        (Self::naisargika_maitri(self, other)
            + Self::tatkalika_maitri(d1_signs[self.idx()], d1_signs[other.idx()]))
        .clamp(-2, 2)
    }

    /// Surya Siddhanta planetary combustion orb from Sun in degrees.
    pub const fn combustion_orb(self, is_retrograde: bool) -> f64 {
        match self {
            Graha::Sun => 0.0,
            Graha::Moon => 12.0,
            Graha::Mars => 17.0,
            Graha::Mercury => if is_retrograde { 12.0 } else { 14.0 },
            Graha::Jupiter => 11.0,
            Graha::Venus => if is_retrograde { 8.0 } else { 10.0 },
            Graha::Saturn => 15.0,
        }
    }
}
