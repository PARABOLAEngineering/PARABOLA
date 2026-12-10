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
    RohiniPaksha       => (laminar_one::bindings::PB_SIDM_ROHINI_PAKSHA, "Rohini-paksha (Aldebaran 16\u{00b0}40' Tau)"),
    Dulakara           => (laminar_one::bindings::PB_SIDM_DULAKARA, "Dulakara (zero 232 CE)"),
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

// ── Dasha data ──────────────────────────────────────────────────────────────

pub const DAYS_TROPICAL_YEAR: f64 = 365.242199;

pub const DAYS_JULIAN_YEAR: f64 = 365.25;

pub const DAYS_SIDEREAL_YEAR: f64 = 365.256363;

pub const DAYS_SAVANA_YEAR: f64 = 360.0;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DashaYearBasis {
    #[serde(rename = "tropical_365_2422")]
    Tropical3652422,
    #[serde(rename = "julian_365_25")]
    Julian36525,
    #[serde(rename = "sidereal_365_2564")]
    Sidereal3652564,
    #[serde(rename = "savana_360")]
    Savana360,
}

impl DashaYearBasis {
    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        match raw.trim().to_ascii_lowercase().replace(['-', '.'], "_").as_str() {
            "" | "tropical_365_2422" | "tropical" | "solar" | "365_2422" | "gregorian" => {
                Ok(Self::Tropical3652422)
            }
            "julian_365_25" | "julian" | "365_25" => Ok(Self::Julian36525),
            "sidereal_365_2564" | "sidereal" | "365_2564" => Ok(Self::Sidereal3652564),
            "savana_360" | "savana" | "360" | "lunar_360" => Ok(Self::Savana360),
            other => Err(format!(
                "Unsupported dasha year basis '{other}'. Expected tropical_365_2422, julian_365_25, sidereal_365_2564, or savana_360."
            )),
        }
    }

    pub fn id(self) -> &'static str {
        match self {
            Self::Tropical3652422 => "tropical_365_2422",
            Self::Julian36525 => "julian_365_25",
            Self::Sidereal3652564 => "sidereal_365_2564",
            Self::Savana360 => "savana_360",
        }
    }

    pub fn days_per_year(self) -> f64 {
        match self {
            Self::Tropical3652422 => DAYS_TROPICAL_YEAR,
            Self::Julian36525 => DAYS_JULIAN_YEAR,
            Self::Sidereal3652564 => DAYS_SIDEREAL_YEAR,
            Self::Savana360 => DAYS_SAVANA_YEAR,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DashaPeriod {
    pub level: u8,
    pub system: String,
    pub lord: String,
    pub lord_sanskrit: String,
    pub lord_glyph: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub yogini_name: Option<String>,
    pub path: String,
    pub lord_index: u8,
    pub start_jd: f64,
    pub unclipped_start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
    pub duration_days: f64,
    pub duration_years: f64,
    pub is_birth_balance: bool,
    pub is_active: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub subperiods: Vec<DashaPeriod>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DashaShiftNotice {
    pub level: u8,
    pub level_label: String,
    pub lord: String,
    pub path: String,
    pub start_jd: f64,
    pub start_utc: String,
    pub days_until: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActiveDashaStack {
    pub reference_jd_ut: f64,
    pub reference_utc: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mahadasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub antardasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pratyantardasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sookshmadasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pranadasha: Option<DashaPeriod>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_antardasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_pratyantardasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_sookshmadasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_pranadasha_shift: Option<DashaShiftNotice>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub next_mahadasha_shift: Option<DashaShiftNotice>,
    pub summary_line: String,
}

/// Lightweight Vimshottari summary automatically embedded in sidereal `FullChartAnalysis`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChartDashaSummary {
    pub system: String,
    pub system_label: String,
    pub year_basis: String,
    pub ayanamsa_id: i32,
    pub ayanamsa_name: String,
    pub ayanamsa_deg: f64,
    pub moon_sidereal_lon: f64,
    pub nakshatra_index: u8,
    pub nakshatra_name: String,
    pub nakshatra_pada: u8,
    pub nakshatra_lord: String,
    pub nakshatra_elapsed_pct: f64,
    pub birth_balance_years: f64,
    pub birth_balance_display: String,
    pub active: ActiveDashaStack,
    pub mahadashas: Vec<DashaPeriod>,
}

// ── Varga data ──────────────────────────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "UPPERCASE")]
pub enum VargaDivision {
    D1, D2, D3, D4, D5, D6, D7, D8, D9, D10, D12, D16, D20, D24, D27, D30, D40, D45, D60, D81,
    D108, D150,
}

impl VargaDivision {
    pub const SHODASHAVARGA_16: [Self; 16] = [
        Self::D1, Self::D2, Self::D3, Self::D4, Self::D7, Self::D9, Self::D10, Self::D12,
        Self::D16, Self::D20, Self::D24, Self::D27, Self::D30, Self::D40, Self::D45, Self::D60,
    ];

    pub const SAPTAVARGA_7: [Self; 7] = [
        Self::D1, Self::D2, Self::D3, Self::D7, Self::D9, Self::D12, Self::D30,
    ];

    pub const ALL_RESEARCH: [Self; 19] = [
        Self::D1, Self::D2, Self::D3, Self::D4, Self::D7, Self::D9, Self::D10, Self::D12,
        Self::D16, Self::D20, Self::D24, Self::D27, Self::D30, Self::D40, Self::D45, Self::D60,
        Self::D81, Self::D108, Self::D150,
    ];

    pub const ALL_22: [Self; 22] = [
        Self::D1, Self::D2, Self::D3, Self::D4, Self::D5, Self::D6, Self::D7, Self::D8,
        Self::D9, Self::D10, Self::D12, Self::D16, Self::D20, Self::D24, Self::D27, Self::D30,
        Self::D40, Self::D45, Self::D60, Self::D81, Self::D108, Self::D150,
    ];

    pub const fn code(self) -> &'static str {
        match self {
            Self::D1 => "D1", Self::D2 => "D2", Self::D3 => "D3", Self::D4 => "D4", Self::D5 => "D5",
            Self::D6 => "D6", Self::D7 => "D7", Self::D8 => "D8", Self::D9 => "D9", Self::D10 => "D10",
            Self::D12 => "D12", Self::D16 => "D16", Self::D20 => "D20", Self::D24 => "D24", Self::D27 => "D27",
            Self::D30 => "D30", Self::D40 => "D40", Self::D45 => "D45", Self::D60 => "D60", Self::D81 => "D81",
            Self::D108 => "D108", Self::D150 => "D150",
        }
    }

    pub const fn divisor(self) -> u16 {
        match self {
            Self::D1 => 1, Self::D2 => 2, Self::D3 => 3, Self::D4 => 4, Self::D5 => 5,
            Self::D6 => 6, Self::D7 => 7, Self::D8 => 8, Self::D9 => 9, Self::D10 => 10,
            Self::D12 => 12, Self::D16 => 16, Self::D20 => 20, Self::D24 => 24, Self::D27 => 27,
            Self::D30 => 30, Self::D40 => 40, Self::D45 => 45, Self::D60 => 60, Self::D81 => 81,
            Self::D108 => 108, Self::D150 => 150,
        }
    }

    pub const fn sanskrit_name(self) -> &'static str {
        match self {
            Self::D1 => "Rashi", Self::D2 => "Hora", Self::D3 => "Drekkana",
            Self::D4 => "Chaturthamsha", Self::D5 => "Panchamsha", Self::D6 => "Shashthamsha",
            Self::D7 => "Saptamsha", Self::D8 => "Ashtamsha", Self::D9 => "Navamsha",
            Self::D10 => "Dashamsha", Self::D12 => "Dwadashamsha", Self::D16 => "Shodashamsha",
            Self::D20 => "Vimshamsha", Self::D24 => "Chaturvimshamsha",
            Self::D27 => "Saptavimshamsha", Self::D30 => "Trimshamsha",
            Self::D40 => "Khavedamsha", Self::D45 => "Akshavedamsha",
            Self::D60 => "Shashtiamsha", Self::D81 => "Navanavamsha",
            Self::D108 => "Ashtottaramsha", Self::D150 => "Nadiamsha",
        }
    }

    pub const fn english_name(self) -> &'static str {
        match self {
            Self::D1 => "Main Birth Chart",
            Self::D2 => "Wealth & Sustenance",
            Self::D3 => "Siblings & Courage",
            Self::D4 => "Property & Fortune",
            Self::D5 => "Fame & Authority",
            Self::D6 => "Health & Obstacles",
            Self::D7 => "Children & Progeny",
            Self::D8 => "Longevity & Trials",
            Self::D9 => "Dharma, Marriage & Inner Strength",
            Self::D10 => "Career & Status",
            Self::D12 => "Parents & Lineage",
            Self::D16 => "Vehicles & Comforts",
            Self::D20 => "Spiritual Practice",
            Self::D24 => "Education & Learning",
            Self::D27 => "Physical & Mental Strength",
            Self::D30 => "Misfortunes & Remedies",
            Self::D40 => "Maternal Legacy & Auspiciousness",
            Self::D45 => "Paternal Legacy & Character",
            Self::D60 => "Past Karma & Root Destiny",
            Self::D81 => "Nava-Navamsha Micro-Harmony",
            Self::D108 => "Ashtottaramsha Fate",
            Self::D150 => "Nadiamsha Subtle Timing",
        }
    }

    pub const fn traditional_domain(self) -> &'static str {
        match self {
            Self::D1 => "Self & Body",
            Self::D2 => "Wealth & Family",
            Self::D3 => "Courage & Siblings",
            Self::D4 => "Home & Assets",
            Self::D5 => "Merit & Authority",
            Self::D6 => "Debts & Illness",
            Self::D7 => "Progeny & Creativity",
            Self::D8 => "Longevity & Crises",
            Self::D9 => "Spouse & Dharma",
            Self::D10 => "Karma & Career",
            Self::D12 => "Parents & Ancestors",
            Self::D16 => "Conveyances & Joy",
            Self::D20 => "Upasana & Devotion",
            Self::D24 => "Siddha Vidya & Study",
            Self::D27 => "Bala & Stamina",
            Self::D30 => "Arishta & Protection",
            Self::D40 => "Khaveda Auspiciousness",
            Self::D45 => "Akshaveda Conduct",
            Self::D60 => "Past-Life Karma",
            Self::D81 => "Subtle Harmony",
            Self::D108 => "108-Fold Destiny",
            Self::D150 => "Subtle Birth-Clock",
        }
    }

    pub fn from_code(raw: &str) -> Result<Self, String> {
        let up = raw.trim().to_ascii_uppercase();
        let trimmed = up.strip_prefix('D').unwrap_or(&up);
        let n: u16 = trimmed.parse().map_err(|_| format!("Invalid varga '{raw}'"))?;
        Self::ALL_22
            .into_iter()
            .find(|v| v.divisor() == n)
            .ok_or_else(|| format!("Unsupported varga D{n}"))
    }
}

/// Normalizes a Varga code (`"d9"` / `"9"` -> `"D9"`), falling back to `"D1"`.
pub fn normalize_varga_code(raw: Option<&str>) -> String {
    raw.and_then(|s| VargaDivision::from_code(s).ok())
        .unwrap_or(VargaDivision::D1)
        .code()
        .to_string()
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D2Convention { #[default] Parashara, Parivrittidvaya, Kashinatha, Somanatha, Jagannatha }

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D3Convention { #[default] Parashara, Jagannatha, Somanatha, Parivrittitraya }

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D24Convention { #[default] ParasharaForward, ParasharaReverseEven }

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D30Convention { #[default] ParasharaUnequal, ParivrittiEqual }

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D60Convention { #[default] ParasharaFromSign, FromAriesCyclic }

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D108Convention { #[default] D9OfD12, D12OfD9, CyclicAries }

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum D150Convention { #[default] Equal150, UnequalShodashavarga150 }

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaConventions {
    #[serde(default)] pub d2: D2Convention,
    #[serde(default)] pub d3: D3Convention,
    #[serde(default)] pub d24: D24Convention,
    #[serde(default)] pub d30: D30Convention,
    #[serde(default)] pub d60: D60Convention,
    #[serde(default)] pub d108: D108Convention,
    #[serde(default)] pub d150: D150Convention,
}

/// Metadata attached to a graphical `FullChartAnalysis` projected to any D1–D150 division.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VargaAnalysisMeta {
    pub code: String,
    pub divisor: u16,
    pub sanskrit_name: String,
    pub english_name: String,
    pub domain: String,
    pub conventions: VargaConventions,
    pub base_asc_lon: f64,
}

// ── Moon phases and aspect channels ─────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum MoonPhaseOctant {
    NewMoon,
    WaxingCrescent,
    FirstQuarter,
    WaxingGibbous,
    FullMoon,
    WaningGibbous,
    LastQuarter,
    WaningCrescent,
}

impl MoonPhaseOctant {
    pub const ALL: [MoonPhaseOctant; 8] = [
        Self::NewMoon,
        Self::WaxingCrescent,
        Self::FirstQuarter,
        Self::WaxingGibbous,
        Self::FullMoon,
        Self::WaningGibbous,
        Self::LastQuarter,
        Self::WaningCrescent,
    ];

    pub fn from_elongation_deg(elong_deg: f64) -> Self {
        let phase = elong_deg.rem_euclid(360.0);
        if phase < 22.5 || phase >= 337.5 {
            Self::NewMoon
        } else if phase < 67.5 {
            Self::WaxingCrescent
        } else if phase < 112.5 {
            Self::FirstQuarter
        } else if phase < 157.5 {
            Self::WaxingGibbous
        } else if phase < 202.5 {
            Self::FullMoon
        } else if phase < 247.5 {
            Self::WaningGibbous
        } else if phase < 292.5 {
            Self::LastQuarter
        } else {
            Self::WaningCrescent
        }
    }

    pub fn octant_index(self) -> u8 {
        match self {
            Self::NewMoon => 0,
            Self::WaxingCrescent => 1,
            Self::FirstQuarter => 2,
            Self::WaxingGibbous => 3,
            Self::FullMoon => 4,
            Self::WaningGibbous => 5,
            Self::LastQuarter => 6,
            Self::WaningCrescent => 7,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::NewMoon => "New Moon",
            Self::WaxingCrescent => "Waxing Crescent",
            Self::FirstQuarter => "First Quarter",
            Self::WaxingGibbous => "Waxing Gibbous",
            Self::FullMoon => "Full Moon",
            Self::WaningGibbous => "Waning Gibbous",
            Self::LastQuarter => "Last Quarter",
            Self::WaningCrescent => "Waning Crescent",
        }
    }

    pub fn symbol(self) -> &'static str {
        match self {
            Self::NewMoon => "🌑",
            Self::WaxingCrescent => "🌒",
            Self::FirstQuarter => "🌓",
            Self::WaxingGibbous => "🌔",
            Self::FullMoon => "🌕",
            Self::WaningGibbous => "🌖",
            Self::LastQuarter => "🌗",
            Self::WaningCrescent => "🌘",
        }
    }

    pub fn parse_loose(raw: &str) -> Result<Self, String> {
        let norm = raw.trim().to_ascii_lowercase().replace(['_', '-', ' '], "");
        match norm.as_str() {
            "newmoon" | "new" | "0" => Ok(Self::NewMoon),
            "waxingcrescent" | "1" => Ok(Self::WaxingCrescent),
            "firstquarter" | "waxingquarter" | "2" => Ok(Self::FirstQuarter),
            "waxinggibbous" | "3" => Ok(Self::WaxingGibbous),
            "fullmoon" | "full" | "4" => Ok(Self::FullMoon),
            "waninggibbous" | "disseminating" | "5" => Ok(Self::WaningGibbous),
            "lastquarter" | "thirdquarter" | "waningquarter" | "6" => Ok(Self::LastQuarter),
            "waningcrescent" | "balsamic" | "7" => Ok(Self::WaningCrescent),
            _ => Err(format!("Unknown Moon phase '{raw}'")),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AspectChannel {
    #[default]
    Zodiacal,
    Antiscia,
    ContraAntiscia,
}
