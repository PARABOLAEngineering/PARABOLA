//! Plain chart data shared by every astrology module: point IDs, chart
//! types and small pure helpers. Sits at the bottom of the `astro` layer so
//! the modules above can share it without depending on each other.

use std::os::raw::c_char;

use chrono::{NaiveDate, NaiveDateTime, TimeZone};
use chrono_tz::Tz;
use laminar_one::bindings::{
    SE_SIDM_ALDEBARAN_15TAU, SE_SIDM_ARYABHATA, SE_SIDM_ARYABHATA_522, SE_SIDM_ARYABHATA_MSUN,
    SE_SIDM_B1950, SE_SIDM_BABYL_BRITTON, SE_SIDM_BABYL_ETPSC, SE_SIDM_BABYL_HUBER,
    SE_SIDM_BABYL_KUGLER1, SE_SIDM_BABYL_KUGLER2, SE_SIDM_BABYL_KUGLER3, SE_SIDM_DELUCE,
    SE_SIDM_DJWHAL_KHUL, SE_SIDM_FAGAN_BRADLEY, SE_SIDM_GALALIGN_MARDYKS, SE_SIDM_GALCENT_0SAG,
    SE_SIDM_GALCENT_COCHRANE, SE_SIDM_GALCENT_MULA_WILHELM, SE_SIDM_GALCENT_RGILBRAND,
    SE_SIDM_GALEQU_FIORENZA, SE_SIDM_GALEQU_IAU1958, SE_SIDM_GALEQU_MULA, SE_SIDM_GALEQU_TRUE,
    SE_SIDM_HIPPARCHOS, SE_SIDM_J1900, SE_SIDM_J2000, SE_SIDM_JN_BHASIN, SE_SIDM_KRISHNAMURTI,
    SE_SIDM_KRISHNAMURTI_VP291, SE_SIDM_LAHIRI, SE_SIDM_LAHIRI_1940, SE_SIDM_LAHIRI_ICRC,
    SE_SIDM_LAHIRI_VP285, SE_SIDM_RAMAN, SE_SIDM_SASSANIAN, SE_SIDM_SS_CITRA, SE_SIDM_SS_REVATI,
    SE_SIDM_SURYASIDDHANTA, SE_SIDM_SURYASIDDHANTA_MSUN, SE_SIDM_TRUE_CITRA, SE_SIDM_TRUE_MULA,
    SE_SIDM_TRUE_PUSHYA, SE_SIDM_TRUE_REVATI, SE_SIDM_TRUE_SHEORAN, SE_SIDM_USHASHASHI,
    SE_SIDM_VALENS_MOON, SE_SIDM_YUKTESHWAR, SE_ECL_NUT, SE_GREG_CAL, swe_calc_ut, swe_revjul,
};
use serde::{Deserialize, Serialize};

/// Synthetic body ID representing the opposite Lunar Node (`North Node + 180°`).
pub const SOUTH_NODE_ID: i32 = -101;

pub const ASC_ID: i32 = -201;
pub const MC_ID: i32 = -202;
pub const DSC_ID: i32 = -203;
pub const IC_ID: i32 = -204;
pub const VERTEX_ID: i32 = -205;
pub const ANTI_VERTEX_ID: i32 = -206;
pub const EAST_POINT_ID: i32 = -207;
pub const FORTUNE_ID: i32 = -301;
pub const SPIRIT_ID: i32 = -302;

macro_rules! define_house_systems {
    ($( $variant:ident => ($code:expr, $label:expr) ),+ $(,)?) => {
        #[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
        pub enum HouseSystem { $( $variant, )+ }

        impl HouseSystem {
            pub fn code(&self) -> i32 {
                match self { $( Self::$variant => $code as i32, )+ }
            }

            pub fn from_code_str(code: &str) -> Option<HouseSystem> {
                let ch = code.trim().chars().next()?.to_ascii_uppercase();
                Self::all().iter().copied().find(|hs| (hs.code() as u8 as char) == ch)
            }

            pub fn label(&self) -> &'static str {
                match self { $( Self::$variant => $label, )+ }
            }

            pub fn all() -> &'static [HouseSystem] {
                static ALL: &[HouseSystem] = &[$( HouseSystem::$variant, )+];
                ALL
            }
        }
    };
}

define_house_systems! {
    WholeSign     => ('W', "Whole Sign"),
    Placidus      => ('P', "Placidus"),
    Koch          => ('K', "Koch"),
    Equal         => ('E', "Equal"),
    Porphyry      => ('O', "Porphyry"),
    Regiomontanus => ('R', "Regiomontanus"),
    Campanus      => ('C', "Campanus"),
    Alcabitius    => ('B', "Alcabitius"),
    Topocentric   => ('T', "Topocentric (Polich/Page)"),
    Meridian      => ('X', "Meridian (Axial Rotation)"),
    Vehlow        => ('V', "Vehlow Equal"),
    Horizontal    => ('H', "Horizontal/Azimuth"),
    Morinus       => ('M', "Morinus (Equatorial)"),
    Krusinski     => ('U', "Krusinski-Pisa-Goelzer"),
    Apc           => ('Y', "APC Houses"),
    Sunshine      => ('I', "Sunshine (Treindl)"),
    PullenSd      => ('L', "Pullen SD (Sinusoidal Delta)"),
    PullenSr      => ('Q', "Pullen SR (Sinusoidal Ratio)"),
    Sripati       => ('S', "Sripati (Vedic Bhava)"),
    Carter        => ('F', "Carter Poli-Equatorial"),
    EqualMc       => ('D', "Equal from MC"),
    AriesZero     => ('N', "Whole Sign 0° Aries"),
}

impl Default for HouseSystem {
    fn default() -> Self {
        HouseSystem::WholeSign
    }
}

macro_rules! define_ayanamsas {
    ($( $variant:ident => ($body_id:expr, $label:expr) ),+ $(,)?) => {
        #[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
        pub enum Ayanamsa { $( $variant, )+ }

        impl Ayanamsa {
            pub fn code(self) -> i32 {
                match self { $( Self::$variant => $body_id as i32, )+ }
            }

            pub fn label(&self) -> &'static str {
                match self { $( Self::$variant => $label, )+ }
            }

            pub fn all() -> &'static [Ayanamsa] {
                static ALL: &[Ayanamsa] = &[$( Ayanamsa::$variant, )+];
                ALL
            }
        }
    };
}

define_ayanamsas! {
    FaganBradley       => (SE_SIDM_FAGAN_BRADLEY, "Fagan/Bradley"),
    Lahiri             => (SE_SIDM_LAHIRI, "Lahiri"),
    Deluce             => (SE_SIDM_DELUCE, "De Luce"),
    Raman              => (SE_SIDM_RAMAN, "Raman"),
    Ushashashi         => (SE_SIDM_USHASHASHI, "Ushashashi"),
    Krishnamurti       => (SE_SIDM_KRISHNAMURTI, "Krishnamurti"),
    DjwhalKhul         => (SE_SIDM_DJWHAL_KHUL, "Djwhal Khul"),
    Yukteshwar         => (SE_SIDM_YUKTESHWAR, "Sri Yukteswar"),
    JnBhasin           => (SE_SIDM_JN_BHASIN, "J.N. Bhasin"),
    BabylKugler1       => (SE_SIDM_BABYL_KUGLER1, "Babylonian (Kugler 1)"),
    BabylKugler2       => (SE_SIDM_BABYL_KUGLER2, "Babylonian (Kugler 2)"),
    BabylKugler3       => (SE_SIDM_BABYL_KUGLER3, "Babylonian (Kugler 3)"),
    BabylHuber         => (SE_SIDM_BABYL_HUBER, "Babylonian (Huber)"),
    BabylEtpsc         => (SE_SIDM_BABYL_ETPSC, "Babylonian (EtPSC)"),
    Aldebaran15Tau     => (SE_SIDM_ALDEBARAN_15TAU, "Aldebaran 15 Tau"),
    Hipparchos         => (SE_SIDM_HIPPARCHOS, "Hipparchos"),
    Sassanian          => (SE_SIDM_SASSANIAN, "Sassanian"),
    Galcent0Sag        => (SE_SIDM_GALCENT_0SAG, "Galactic Center 0\u{00b0} Sag"),
    J2000              => (SE_SIDM_J2000, "J2000"),
    J1900              => (SE_SIDM_J1900, "J1900"),
    B1950              => (SE_SIDM_B1950, "B1950"),
    SuryaSiddhanta     => (SE_SIDM_SURYASIDDHANTA, "Surya Siddhanta"),
    SuryaSiddhantaMsun => (SE_SIDM_SURYASIDDHANTA_MSUN, "Surya Siddhanta, Mean Sun"),
    Aryabhata          => (SE_SIDM_ARYABHATA, "Aryabhata"),
    AryabhataMsun      => (SE_SIDM_ARYABHATA_MSUN, "Aryabhata, Mean Sun"),
    SsRevati           => (SE_SIDM_SS_REVATI, "SS Revati"),
    SsCitra            => (SE_SIDM_SS_CITRA, "SS Citra"),
    TrueCitra          => (SE_SIDM_TRUE_CITRA, "True Citra"),
    TrueRevati         => (SE_SIDM_TRUE_REVATI, "True Revati"),
    TruePushya         => (SE_SIDM_TRUE_PUSHYA, "True Pushya"),
    GalcentRgilbrand   => (SE_SIDM_GALCENT_RGILBRAND, "Galactic Center (Gilbrand)"),
    GalequIau1958      => (SE_SIDM_GALEQU_IAU1958, "Galactic Equator IAU 1958"),
    GalequTrue         => (SE_SIDM_GALEQU_TRUE, "Galactic Equator True"),
    GalequMula         => (SE_SIDM_GALEQU_MULA, "Galactic Equator Mula"),
    GalalignMardyks    => (SE_SIDM_GALALIGN_MARDYKS, "Galactic Alignment (Mardyks)"),
    TrueMula           => (SE_SIDM_TRUE_MULA, "True Mula"),
    GalcentMulaWilhelm => (SE_SIDM_GALCENT_MULA_WILHELM, "Galactic Center Mula (Wilhelm)"),
    Aryabhata522       => (SE_SIDM_ARYABHATA_522, "Aryabhata 522"),
    BabylBritton       => (SE_SIDM_BABYL_BRITTON, "Babylonian (Britton)"),
    TrueSheoran        => (SE_SIDM_TRUE_SHEORAN, "True Sheoran"),
    GalcentCochrane    => (SE_SIDM_GALCENT_COCHRANE, "Galactic Center (Cochrane)"),
    GalequFiorenza     => (SE_SIDM_GALEQU_FIORENZA, "Galactic Equator (Fiorenza)"),
    ValensMoon         => (SE_SIDM_VALENS_MOON, "Valens Moon"),
    Lahiri1940         => (SE_SIDM_LAHIRI_1940, "Lahiri 1940"),
    LahiriVp285        => (SE_SIDM_LAHIRI_VP285, "Lahiri VP285"),
    KrishnamurtiVp291  => (SE_SIDM_KRISHNAMURTI_VP291, "Krishnamurti VP291"),
    LahiriIcrc         => (SE_SIDM_LAHIRI_ICRC, "Lahiri ICRC"),
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
pub enum ZodiacCalculation {
    Tropical,
    Sidereal { ayanamsa: Ayanamsa },
}

impl ZodiacCalculation {
    pub fn label(&self) -> String {
        match self {
            ZodiacCalculation::Tropical => "Tropical".to_string(),
            ZodiacCalculation::Sidereal { ayanamsa } => format!("Sidereal ({})", ayanamsa.label()),
        }
    }
}

impl Default for ZodiacCalculation {
    fn default() -> Self {
        ZodiacCalculation::Tropical
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChartOptions {
    pub house_system: HouseSystem,
    pub zodiac: ZodiacCalculation,
}

impl Default for ChartOptions {
    fn default() -> Self {
        Self {
            house_system: HouseSystem::default(),
            zodiac: ZodiacCalculation::default(),
        }
    }
}

/// Convert a Julian Day (UT) back to a NaiveDateTime (UTC).
pub fn jd_to_utc(jd: f64) -> NaiveDateTime {
    let mut y = 0;
    let mut m = 0;
    let mut d = 0;
    let mut h = 0.0;

    // Pre-round by 0.5 seconds before swe_revjul so 23:59:59.999 rolls cleanly into next calendar day.
    unsafe {
        swe_revjul(jd + 0.5 / 86400.0, SE_GREG_CAL as i32, &mut y, &mut m, &mut d, &mut h);
    }

    let total_sec = (h.max(0.0) * 3600.0).floor() as u32;
    let hour = (total_sec / 3600).min(23);
    let rem_sec = total_sec % 3600;
    let minute = rem_sec / 60;
    let second = rem_sec % 60;

    NaiveDate::from_ymd_opt(y, m as u32, d as u32)
        .unwrap_or_default()
        .and_hms_opt(hour, minute, second)
        .unwrap_or_default()
}

/// A single planet’s position.
#[derive(Debug, Clone)]
pub struct PlanetPosition {
    pub name: &'static str,
    pub ipl: i32,
    pub lon: f64,
    pub lat: f64,
    pub distance: f64,
    pub ra: f64,
    pub dec: f64,
}

/// Houses + planets for a single chart.
#[derive(Debug, Clone)]
pub struct Chart {
    pub jd_ut: f64,
    pub planets: Vec<PlanetPosition>,
    /// cusps[1..=12] contain house cusps; index 0 is unused (0.0)
    pub houses: Option<[f64; 13]>,
    /// ascmc array from legacy ephemeris (ASC, MC, etc.)
    pub ascmc: Option<[f64; 10]>,
    pub options: ChartOptions,
}

pub(crate) fn true_obliquity_deg(jd_ut: f64) -> f64 {
    let mut nut_xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc_ut(
            jd_ut,
            SE_ECL_NUT as i32,
            0,
            nut_xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc >= 0 { nut_xx[0] } else { 23.4392911 }
}

/// Local wall-clock time in `tz` to UTC. Ambiguous (fall-back) times take the
/// later instant. A time inside a spring-forward gap is read in the offset in
/// force just before the jump, as an unchanged clock would show it
/// (02:30 in New York's 1h gap -> 07:30 UTC), so gaps of any length work.
pub(crate) fn local_to_utc_in_tz(tz: Tz, ndt: chrono::NaiveDateTime) -> Option<chrono::NaiveDateTime> {
    use chrono::Offset;
    if let Some(dt) = tz.from_local_datetime(&ndt).latest() {
        return Some(dt.naive_utc());
    }
    let before = tz.from_local_datetime(&(ndt - chrono::Duration::hours(3))).earliest()?;
    Some(ndt - chrono::Duration::seconds(before.offset().fix().local_minus_utc() as i64))
}
