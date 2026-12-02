use laminar_one::{fnlookup, fnmap::FnId};

use std::os::raw::c_char;

use chrono::{Datelike, NaiveDate, NaiveDateTime, NaiveTime, Timelike, Utc};
use chrono_tz::Tz;
use serde::{Deserialize, Serialize};

use crate::birthdata::{BirthData, BirthTime};
use crate::location::Location;
use crate::lots::compute_all_hermetic;
use crate::soa::{BodyState, ChartSoA};
use crate::zodiac::ZodiacPosition;
use laminar_one::bindings::{
    SE_CERES, SE_CHIRON, SE_ECL_NUT, SE_GREG_CAL, SE_JUNO, SE_JUPITER, SE_MARS, SE_MERCURY,
    SE_MOON, SE_NEPTUNE, SE_PALLAS, SE_PHOLUS, SE_PLUTO, SE_SATURN, SE_SIDM_ALDEBARAN_15TAU,
    SE_SIDM_ARYABHATA, SE_SIDM_ARYABHATA_522, SE_SIDM_ARYABHATA_MSUN, SE_SIDM_B1950,
    SE_SIDM_BABYL_BRITTON, SE_SIDM_BABYL_ETPSC, SE_SIDM_BABYL_HUBER, SE_SIDM_BABYL_KUGLER1,
    SE_SIDM_BABYL_KUGLER2, SE_SIDM_BABYL_KUGLER3, SE_SIDM_DELUCE, SE_SIDM_DJWHAL_KHUL,
    SE_SIDM_FAGAN_BRADLEY, SE_SIDM_GALALIGN_MARDYKS, SE_SIDM_GALCENT_0SAG,
    SE_SIDM_GALCENT_COCHRANE, SE_SIDM_GALCENT_MULA_WILHELM, SE_SIDM_GALCENT_RGILBRAND,
    SE_SIDM_GALEQU_FIORENZA, SE_SIDM_GALEQU_IAU1958, SE_SIDM_GALEQU_MULA, SE_SIDM_GALEQU_TRUE,
    SE_SIDM_HIPPARCHOS, SE_SIDM_J1900, SE_SIDM_J2000, SE_SIDM_JN_BHASIN, SE_SIDM_KRISHNAMURTI,
    SE_SIDM_KRISHNAMURTI_VP291, SE_SIDM_LAHIRI, SE_SIDM_LAHIRI_1940, SE_SIDM_LAHIRI_ICRC,
    SE_SIDM_LAHIRI_VP285, SE_SIDM_RAMAN, SE_SIDM_SASSANIAN, SE_SIDM_SS_CITRA, SE_SIDM_SS_REVATI,
    SE_SIDM_SURYASIDDHANTA, SE_SIDM_SURYASIDDHANTA_MSUN, SE_SIDM_TRUE_CITRA, SE_SIDM_TRUE_MULA,
    SE_SIDM_TRUE_PUSHYA, SE_SIDM_TRUE_REVATI, SE_SIDM_TRUE_SHEORAN, SE_SIDM_USHASHASHI,
    SE_SIDM_VALENS_MOON, SE_SIDM_YUKTESHWAR, SE_SUN, SE_URANUS, SE_VENUS, SE_VESTA,
    SE_EQU2HOR, SEFLG_EQUATORIAL, SEFLG_SIDEREAL, SEFLG_SPEED, SEFLG_SWIEPH, int32, swe_azalt,
    swe_calc_ut, swe_get_ayanamsa_ex_ut, swe_houses_ex2, swe_julday, swe_revjul, swe_sidtime,
};
use laminar_one::{swe_calc_ecl_eq_ut, swe_set_sid_mode_if_changed};

use crate::error::{ParabolaError, ParabolaErrorKind, RecoveryResult};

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

/// The current moment as a Julian Day (UT). Used by non-CLI consumers (e.g.
/// the daemon's "now" state) that don't have a birth/event JD to work from.
pub fn utc_now_jd() -> f64 {
    let now = Utc::now();
    let h_f = now.hour() as f64 + now.minute() as f64 / 60.0 + now.second() as f64 / 3600.0;
    unsafe { swe_julday(now.year(), now.month() as i32, now.day() as i32, h_f, SE_GREG_CAL as i32) }
}

/// Ecliptic longitudes (degrees) of `body_ids` (legacy ephemeris IDs; any
/// length — see `crate::bodies`) at `jd_ut`. A thin façade over
/// `laminar_one::engine` so non-CLI consumers (e.g. the daemon) don't need
/// to depend on the core crate directly.
pub fn compute_planet_longitudes(jd_ut: f64, body_ids: &[i32]) -> Vec<(String, f64)> {
    use laminar_one::engine::parallel_get_chart_planets_batch;

    let jd = [jd_ut];
    let mut lons = vec![0.0f64; body_ids.len()];
    let mut lats = vec![0.0f64; body_ids.len()];
    let mut dists = vec![0.0f64; body_ids.len()];
    let n = parallel_get_chart_planets_batch(&jd, body_ids, &mut lons, &mut lats, &mut dists);

    (0..n)
        .filter(|&i| lons[i].is_finite() && lats[i].is_finite())
        .map(|i| (crate::bodies::body_name(body_ids[i]), lons[i]))
        .collect()
}

/// Looks up a city by name (exact, case-insensitive) in the bundled
/// cities500 database, falling back to the embedded `location.soa.bin` database
/// on mobile platforms where external `data/cities500.tsv` is absent.
pub fn lookup_city(name: &str) -> Option<(f64, f64)> {
    laminar_one::engine::LOCATION_DB
        .as_ref()
        .and_then(|db| db.lookup(name))
        .map(|c| (c.latitude, c.longitude))
        .or_else(|| crate::location::find_city(name).map(|c| (c.latitude, c.longitude)))
}

/// Finds the next (or previous, if `!forward`) time `planet_id` (an SE
/// planet ID) crosses `target_lon` within `[jd_start, jd_end]`.
pub fn find_planet_ingress(
    jd_start: f64,
    jd_end: f64,
    planet_id: i32,
    target_lon: f64,
    forward: bool,
) -> Option<f64> {
    laminar_one::engine::find_planet_ingress_in_window(jd_start, jd_end, planet_id, target_lon, forward)
}

/// One tracked body's ecliptic position, as returned by
/// [`compute_planet_positions`] — the shared result type for the FFI layer
/// and the daemon's `GetChartPlanets` intent.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlanetLonLatDist {
    pub name: String,
    pub lon: f64,
    pub lat: f64,
    pub dist: f64,
}

/// Ecliptic lon/lat/distance of `body_ids` (legacy ephemeris IDs; any
/// length — see `crate::bodies`) at `jd_ut`.
pub fn compute_planet_positions(jd_ut: f64, body_ids: &[i32]) -> Vec<PlanetLonLatDist> {
    use laminar_one::engine::parallel_get_chart_planets_batch;

    let jd = [jd_ut];
    let mut lons = vec![0.0f64; body_ids.len()];
    let mut lats = vec![0.0f64; body_ids.len()];
    let mut dists = vec![0.0f64; body_ids.len()];
    let n = parallel_get_chart_planets_batch(&jd, body_ids, &mut lons, &mut lats, &mut dists);

    (0..n)
        .filter(|&i| lons[i].is_finite() && lats[i].is_finite() && dists[i].is_finite())
        .map(|i| PlanetLonLatDist {
            name: crate::bodies::body_name(body_ids[i]),
            lon: lons[i],
            lat: lats[i],
            dist: dists[i],
        })
        .collect()
}

/// House cusps (1..=12, index 0 unused) and the ASC/MC/ARMC/... `ascmc` array
/// for a single JD/location/house-system — the shared result type for the
/// FFI layer and the daemon's `GetChartHouses` intent.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HousesResult {
    pub cusps: Vec<f64>,
    pub ascmc: Vec<f64>,
}

/// Computes houses for a single JD/location. `hsys` is the house-system
/// letter code (e.g. `b'P'` for Placidus) as its ASCII value. Returns `None`
/// if the core couldn't compute houses (e.g. an unsupported `hsys`).
pub fn compute_houses_at(jd_ut: f64, geolat: f64, geolon: f64, hsys: i32) -> Option<HousesResult> {
    use laminar_one::engine::parallel_get_chart_houses_batch;

    let jd = [jd_ut];
    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let count = parallel_get_chart_houses_batch(&jd, &[geolat], &[geolon], hsys, &mut cusps, &mut ascmc);
    if count == 0 {
        return None;
    }
    Some(HousesResult { cusps: cusps.to_vec(), ascmc: ascmc.to_vec() })
}

/// Zodiacal Releasing L1 (major) and L2 (sub) periods from the Lot of
/// Fortune (or Lot of Spirit, if `use_spirit`) of the chart at
/// `jd_ut`/`geolat`/`geolon`. `span_years` is clamped to [1, 150]. Returns
/// `None` if houses/the Ascendant couldn't be computed for this chart.
pub fn zr_periods_for_chart(
    jd_ut: f64,
    geolat: f64,
    geolon: f64,
    hsys: i32,
    span_years: f64,
    use_spirit: bool,
    body_ids: &[i32],
) -> Option<(Vec<crate::zr::ZRPeriod>, Vec<crate::zr::ZRPeriod>)> {
    use crate::lots::{compute_hermetic_lot, HermeticLot};
    use crate::zodiac::Sign;
    use crate::zr::{compute_l1, compute_subperiods};

    let positions = compute_planet_positions(jd_ut, body_ids);
    if positions.is_empty() {
        return None;
    }
    let houses = compute_houses_at(jd_ut, geolat, geolon, hsys)?;
    if houses.ascmc.is_empty() {
        return None;
    }

    // Lot formulas are resolved by planet *name* (see
    // lots::resolve_formula_point_internal), so any body outside the
    // classical seven just won't match a formula — it doesn't need to be
    // excluded here, it simply can't contribute to a Lot.
    let planets: Vec<PlanetPosition> = positions
        .iter()
        .map(|p| PlanetPosition {
            name: crate::bodies::KNOWN_BODIES
                .iter()
                .find(|b| b.name == p.name)
                .map(|b| b.name)
                .unwrap_or("Unknown"),
            ipl: 0,
            lon: p.lon,
            lat: p.lat,
            distance: p.dist,
            ra: 0.0,
            dec: 0.0,
        })
        .collect();

    let mut cusps13 = [0.0f64; 13];
    cusps13.copy_from_slice(&houses.cusps[..13.min(houses.cusps.len())]);
    let mut ascmc10 = [0.0f64; 10];
    ascmc10.copy_from_slice(&houses.ascmc[..10.min(houses.ascmc.len())]);

    let chart = Chart {
        jd_ut,
        planets,
        houses: Some(cusps13),
        ascmc: Some(ascmc10),
        options: ChartOptions::default(),
    };

    // Sect (day/night) needs the Sun specifically — find it by identity, not
    // by assuming it's first in whatever body list the caller passed (ZR
    // returns None if the caller's body_ids didn't include the Sun, since
    // sect can't be determined without it).
    let sun_lon = positions.iter().find(|p| p.name == "Sun")?.lon;
    let val = (sun_lon - ascmc10[0]).rem_euclid(360.0);
    let is_day = val >= 180.0;

    let fortune_lon = compute_hermetic_lot(&chart, HermeticLot::Fortune, is_day)?;
    let fortune_sign = Sign::from_index((fortune_lon / 30.0) as usize);
    let lot_sign = if use_spirit {
        let spirit_lon = compute_hermetic_lot(&chart, HermeticLot::Spirit, is_day)?;
        let spirit_sign = Sign::from_index((spirit_lon / 30.0) as usize);
        // Valens Anthologies IV.4: when Fortune & Spirit share the same sign, Spirit shifts +1 sign.
        if spirit_sign == fortune_sign {
            spirit_sign.next()
        } else {
            spirit_sign
        }
    } else {
        fortune_sign
    };

    let start = jd_to_utc_precise(jd_ut);
    let span = span_years.clamp(1.0, 150.0);
    let mut l1 = compute_l1(start, lot_sign, span);
    let mut l2 = compute_subperiods(&l1, 2);
    crate::zr::annotate_zr_fortune_flags(&mut l1, fortune_sign);
    crate::zr::annotate_zr_fortune_flags(&mut l2, fortune_sign);
    Some((l1, l2))
}

/// Nanosecond-preserving Julian Date -> UTC NaiveDateTime conversion (prevents sub-second drift at ZR L7/L8).
pub fn jd_to_utc_precise(jd: f64) -> NaiveDateTime {
    let mut y: i32 = 0;
    let mut m: i32 = 0;
    let mut d: i32 = 0;
    let mut h: f64 = 0.0;
    unsafe {
        swe_revjul(jd, laminar_one::bindings::SE_GREG_CAL as i32, &mut y, &mut m, &mut d, &mut h);
    }
    let ns = (h * 3_600_000_000_000.0).round() as i64;
    let base = NaiveDate::from_ymd_opt(y, m as u32, d as u32)
        .unwrap_or_else(|| NaiveDate::from_ymd_opt(2000, 1, 1).unwrap())
        .and_hms_opt(0, 0, 0)
        .unwrap();
    base + chrono::Duration::nanoseconds(ns)
}

/// Computes the level-`level` subperiods of a *single* ZR period — the
/// on-demand drill-down for levels beyond L2 (which `zr_periods_for_chart`
/// already returns in full). Pass the parent period's own `startJd`/`endJd`/
/// `sign` (as returned in its JSON) straight back in; `level` is the
/// subperiod level to compute (parent's own level + 1), and must be in
/// 2..=8. Returns `None` for an out-of-range level or unrecognized sign name.
///
/// Computing only one period's children (not the whole tree) keeps this
/// cheap even at L7/L8, where a full tree would be millions of entries.
pub fn zr_subperiods_for_period(
    parent_start_jd: f64,
    parent_end_jd: f64,
    parent_sign_name: &str,
    level: u8,
) -> Option<Vec<crate::zr::ZRPeriod>> {
    use crate::zodiac::Sign;
    use crate::zr::{compute_subperiods, ruler_of, ZRPeriod};

    if !(2..=8).contains(&level) {
        return None;
    }
    let sign = Sign::from_name(parent_sign_name)?;
    let synthetic_parent = ZRPeriod {
        level: level - 1,
        index: 0,
        sign,
        ruler: ruler_of(sign),
        start: jd_to_utc_precise(parent_start_jd),
        end: jd_to_utc_precise(parent_end_jd),
        start_jd: parent_start_jd,
        end_jd: parent_end_jd,
        parent: None,
        is_lob: false,
        fortune_house: None,
        is_peak: false,
        is_pre_peak: false,
        is_post_peak: false,
        is_foreshadowing: false,
    };
    Some(compute_subperiods(&[synthetic_parent], level))
}

/// One astrocartography crossing: the closest city to a planet/angle line —
/// the shared result type for the FFI layer and the daemon's `GetAcgLines`
/// intent.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AcgHit {
    pub planet: String,
    pub angle: String,
    pub city: String,
    pub admin1: String,
    pub country: String,
    pub orb_deg: f64,
    pub distance_km: f64,
    pub population: u32,
}

/// Astrocartography crossings for the chart at `jd_ut`: for each of the 11
/// tracked bodies x 4 angles (MC/IC/ASC/DSC), the single closest city (by
/// angular orb) within `max_orb_deg` (falls back to 5.0 if <= 0).
/// Astrocartography lines depend only on the birth moment, not location.
pub fn acg_lines_for_chart(jd_ut: f64, max_orb_deg: f64, body_ids: &[i32]) -> Vec<AcgHit> {
    use crate::acg::{AcgConfig, CityRecord, PlanetAngle, find_best_acg_city};
    use crate::location::{AllCities, LocationProxy, LOCATIONS_DB};
    use laminar_one::engine::parallel_get_chart_planets_equatorial_batch;
    use rayon::prelude::*;

    const ANGLES: [(PlanetAngle, &str); 4] = [
        (PlanetAngle::Mc, "MC"),
        (PlanetAngle::Ic, "IC"),
        (PlanetAngle::Asc, "ASC"),
        (PlanetAngle::Dsc, "DSC"),
    ];

    let jd = [jd_ut];
    let mut ra = vec![0.0f64; body_ids.len()];
    let mut dec = vec![0.0f64; body_ids.len()];
    let mut dist = vec![0.0f64; body_ids.len()];
    let n = parallel_get_chart_planets_equatorial_batch(&jd, body_ids, &mut ra, &mut dec, &mut dist);
    if n == 0 {
        return Vec::new();
    }

    let gst_rad = compute_gst(jd_ut);
    let max_orb = if max_orb_deg > 0.0 { max_orb_deg } else { 5.0 };

    let combos: Vec<(usize, usize)> = (0..n)
        .filter(|&pi| ra[pi].is_finite() && dec[pi].is_finite())
        .flat_map(|pi| (0..4).map(move |ai| (pi, ai)))
        .collect();

    combos
        .par_iter()
        .filter_map(|&(pi, ai)| {
            let (angle, angle_name) = ANGLES[ai];
            let cfg = AcgConfig {
                ra_rad: ra[pi].to_radians(),
                dec_rad: dec[pi].to_radians(),
                gst_rad,
                angle,
            };

            let cities_iter = AllCities::new(&LOCATIONS_DB);
            let best = find_best_acg_city::<LocationProxy, AllCities>(cfg, cities_iter, max_orb);

            best.map(|h| AcgHit {
                planet: crate::bodies::body_name(body_ids[pi]),
                angle: angle_name.to_string(),
                city: h.city.name().to_string(),
                admin1: h.city.admin1_code().to_string(),
                country: h.city.country_code().to_string(),
                orb_deg: h.orb_deg,
                distance_km: h.distance_km,
                population: h.city.population(),
            })
        })
        .collect()
}

/// One New/Full Moon or eclipse — the shared result type for the FFI layer
/// and the daemon's `GetLunations` intent.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LunationOut {
    pub jd: f64,
    pub kind: String,
    pub ecliptic_longitude: f64,
    pub sign: u8,
    pub is_eclipse: bool,
    pub node_orb: f32,
}

/// Scans for New/Full Moons and eclipses in
/// `[jd_center - days_before, jd_center + days_after]` (each clamped to at
/// most 400 days). Location-independent (geocentric).
pub fn lunations_in_range(jd_center: f64, days_before: f64, days_after: f64) -> Vec<LunationOut> {
    use crate::lunations::{scan_lunations, EphemerisConfig, LunationKind, ScanOptions};

    let before = days_before.abs().min(400.0);
    let after = days_after.abs().min(400.0);

    scan_lunations(
        jd_center - before,
        jd_center + after,
        &EphemerisConfig::default(),
        ScanOptions::default(),
    )
    .iter()
    .map(|l| {
        let kind = match l.kind {
            LunationKind::New => "New",
            LunationKind::Full => "Full",
            LunationKind::SolarEclipse => "SolarEclipse",
            LunationKind::LunarEclipse => "LunarEclipse",
        };
        LunationOut {
            jd: l.jd,
            kind: kind.to_string(),
            ecliptic_longitude: l.ecliptic_longitude,
            sign: l.sign,
            is_eclipse: l.is_eclipse,
            node_orb: l.node_orb,
        }
    })
    .collect()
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

struct BodyDef {
    ipl: i32,
    name: &'static str,
}

const BODY_DEFS: &[BodyDef] = &[
    BodyDef {
        ipl: SE_SUN as i32,
        name: "Sun",
    },
    BodyDef {
        ipl: SE_MOON as i32,
        name: "Moon",
    },
    BodyDef {
        ipl: SE_MERCURY as i32,
        name: "Mercury",
    },
    BodyDef {
        ipl: SE_VENUS as i32,
        name: "Venus",
    },
    BodyDef {
        ipl: SE_MARS as i32,
        name: "Mars",
    },
    BodyDef {
        ipl: SE_JUPITER as i32,
        name: "Jupiter",
    },
    BodyDef {
        ipl: SE_SATURN as i32,
        name: "Saturn",
    },
    BodyDef {
        ipl: SE_URANUS as i32,
        name: "Uranus",
    },
    BodyDef {
        ipl: SE_NEPTUNE as i32,
        name: "Neptune",
    },
    BodyDef {
        ipl: SE_PLUTO as i32,
        name: "Pluto",
    },
    BodyDef {
        ipl: SE_CHIRON as i32,
        name: "Chiron",
    },
    BodyDef {
        ipl: SE_PHOLUS as i32,
        name: "Pholus",
    },
    BodyDef {
        ipl: SE_CERES as i32,
        name: "Ceres",
    },
    BodyDef {
        ipl: SE_PALLAS as i32,
        name: "Pallas",
    },
    BodyDef {
        ipl: SE_JUNO as i32,
        name: "Juno",
    },
    BodyDef {
        ipl: SE_VESTA as i32,
        name: "Vesta",
    },
];

/// Compute a natal/event chart from BirthData + optional Location.
///
/// - Uses `swe_calcvec_ut` for planetary positions.
/// - Uses `swe_houses_ex2` for houses, *only* if time is known and location present.
/// - If time is Sunrise/Noon/Unknown:
///   - Planets are computed at a generic mid-day JD
///   - Houses are omitted (`houses = None`, `ascmc = None`)
pub fn compute_chart_from_birth(
    bd: &BirthData,
    loc: Option<&Location>,
    options: &ChartOptions,
    ctx: &crate::runtime::ExecCtx,
) -> RecoveryResult<(Chart, ChartSoA)> {
    let _ctx_compute = ctx.child(crate::runtime::OperationType::ComputeChartFromBirth);
    let jd_ut = birth_to_jd_ut(bd, loc);

    // We now have true UT (if location was available), so we can proceed.
    // swe_calc_ecl_eq_ut expects UT.
    let mut iflag: int32 = (SEFLG_SWIEPH | SEFLG_SPEED) as int32;
    match options.zodiac {
        ZodiacCalculation::Tropical => {
            // Tropical mode does not use sidereal ayanamsa; avoid calling
            // swe_set_sid_mode() which wipes all TLS ephemeris caches.
        }
        ZodiacCalculation::Sidereal { ayanamsa } => unsafe {
            swe_set_sid_mode_if_changed(ayanamsa.code(), 0.0, 0.0);
            iflag |= SEFLG_SIDEREAL as int32;
        },
    }

    let planet_pairs = match compute_planets_with_speeds(jd_ut, iflag, &_ctx_compute) {
        RecoveryResult::Success(p) => p,
        RecoveryResult::Recovered { data, .. } => data,
        RecoveryResult::NeedsUserInput(u) => return RecoveryResult::NeedsUserInput(u),
        RecoveryResult::Fatal(e) => return RecoveryResult::Fatal(e),
    };
    let planets: Vec<PlanetPosition> = planet_pairs.iter().map(|(p, _)| p.clone()).collect();

    let (houses, ascmc) = match (&bd.time, loc) {
        (BirthTime::Known { .. }, Some(location)) => {
            match compute_houses(jd_ut, iflag, location, options.house_system, &_ctx_compute) {
                RecoveryResult::Success(h) => h,
                RecoveryResult::Recovered { data, .. } => data,
                RecoveryResult::NeedsUserInput(u) => return RecoveryResult::NeedsUserInput(u),
                RecoveryResult::Fatal(e) => return RecoveryResult::Fatal(e),
            }
        }
        _ => (None, None),
    };

    let chart = Chart {
        jd_ut,
        planets: planets.clone(),
        houses: houses.clone().map(|h| h),
        ascmc: ascmc.clone().map(|a| a),
        options: options.clone(),
    };

    // --- SoA Construction ---
    let obliquity_deg = true_obliquity_deg(jd_ut);

    // 1. Planets
    let mut soa_planets: Vec<BodyState> = planet_pairs
        .iter()
        .map(|(p, speed)| {
            BodyState {
                name: p.name.to_string(),
                lon: p.lon,
                lat: p.lat,
                dist: p.distance,
                speed: *speed,
                ra: p.ra,
                dec: p.dec,
                position: ZodiacPosition::from_lon(p.lon),
            }
        })
        .collect();

    let sidereal_aya_deg = match options.zodiac {
        ZodiacCalculation::Sidereal { .. } => {
            let mut aya = 0.0f64;
            let mut serr = [0 as c_char; 256];
            let rc = unsafe { swe_get_ayanamsa_ex_ut(jd_ut, iflag, &mut aya, serr.as_mut_ptr()) };
            if rc >= 0 { aya } else { 0.0 }
        }
        ZodiacCalculation::Tropical => 0.0,
    };

    // 1b. Append Angles (Asc, MC) if available
    if let Some(angles) = &ascmc {
        // Ascendant is index 0, MC is index 1
        let asc = angles[0];
        let mc = angles[1];

        soa_planets.push(body_state_from_ecliptic_with_ayanamsa(
            "Ascendant",
            asc,
            0.0,
            0.0,
            obliquity_deg,
            sidereal_aya_deg,
        ));

        soa_planets.push(body_state_from_ecliptic_with_ayanamsa(
            "Midheaven",
            mc,
            0.0,
            0.0,
            obliquity_deg,
            sidereal_aya_deg,
        ));

        soa_planets.push(body_state_from_ecliptic_with_ayanamsa(
            "Descendant",
            (asc + 180.0).rem_euclid(360.0),
            0.0,
            0.0,
            obliquity_deg,
            sidereal_aya_deg,
        ));

        soa_planets.push(body_state_from_ecliptic_with_ayanamsa(
            "IC",
            (mc + 180.0).rem_euclid(360.0),
            0.0,
            0.0,
            obliquity_deg,
            sidereal_aya_deg,
        ));

        soa_planets.push(body_state_from_ecliptic_with_ayanamsa(
            "Vertex",
            angles[3],
            0.0,
            0.0,
            obliquity_deg,
            sidereal_aya_deg,
        ));
    }

    let mut soa_lots = Vec::new();
    if let Some(angles) = &ascmc {
        if let Some(sun) = planets.iter().find(|p| p.name == "Sun") {
            let asc = angles[0];
            let is_day = if let Some(location) = loc {
                let mut xx_eq = [0.0f64; 6];
                let mut serr_s = [0 as c_char; 256];
                let eq_flag = (SEFLG_SWIEPH | SEFLG_SPEED | SEFLG_EQUATORIAL) as int32;
                let rc = unsafe {
                    swe_calc_ut(
                        jd_ut,
                        SE_SUN as i32,
                        eq_flag,
                        xx_eq.as_mut_ptr(),
                        serr_s.as_mut_ptr(),
                    )
                };
                if rc >= 0 {
                    let mut geopos = [location.longitude, location.latitude, 0.0];
                    let mut xin = [xx_eq[0], xx_eq[1], xx_eq[2]];
                    let mut xaz = [0.0f64; 3];
                    unsafe {
                        swe_azalt(
                            jd_ut,
                            SE_EQU2HOR as int32,
                            geopos.as_mut_ptr(),
                            0.0,
                            15.0,
                            xin.as_mut_ptr(),
                            xaz.as_mut_ptr(),
                        );
                    }
                    xaz[2] >= 0.0
                } else {
                    (sun.lon - asc).rem_euclid(360.0) >= 180.0
                }
            } else {
                (sun.lon - asc).rem_euclid(360.0) >= 180.0
            };

            let lots = compute_all_hermetic(&chart, is_day);
            for (lot_enum, lon) in lots {
                let name = format!("{:?}", lot_enum);
                soa_lots.push(body_state_from_ecliptic_with_ayanamsa(
                    name,
                    lon,
                    0.0,
                    0.0,
                    obliquity_deg,
                    sidereal_aya_deg,
                ));
            }
        }
    }

    let soa_midpoints = compute_midpoint_states(&planets, obliquity_deg);

    let soa_houses = houses.map(|h| h[1..=12].to_vec());
    let soa_angles = ascmc.map(|a| a.to_vec());

    let soa = ChartSoA {
        jd_ut,
        planets: soa_planets,
        lots: soa_lots,
        midpoints: soa_midpoints,
        houses: soa_houses,
        angles: soa_angles,
    };

    _ctx_compute.record(crate::runtime::Status::Ok);
    RecoveryResult::Success((chart, soa))
}


// ─────────────────────────────────────────────────────────────
// INTERNAL: JD & EPHEMERIS HELPERS
// ─────────────────────────────────────────────────────────────

/// Resolves a naive local calendar date/time + `Location` into UTC date/time
/// components, via the location's IANA timezone (`Location::timezone`).
/// Falls back to treating the input as already UTC if there's no location,
/// or its timezone string doesn't parse. DST gaps and overlaps are resolved
/// by `analysis::local_to_utc_in_tz`.
///
/// This is the *only* correct way to turn a birth/event's local wall-clock
/// time into a UT Julian Day — never parse the date/time string as if it
/// were already UTC (that silently drops the location's UTC offset, which
/// for a fast-moving point like the Ascendant is wrong by entire signs).
fn local_ndt_to_utc_components(ndt: NaiveDateTime, loc: Option<&Location>) -> (i32, i32, i32, f64) {
    let naive_fallback = || {
        let h_f = ndt.hour() as f64 + ndt.minute() as f64 / 60.0 + ndt.second() as f64 / 3600.0;
        (ndt.year(), ndt.month() as i32, ndt.day() as i32, h_f)
    };

    let Some(l) = loc else { return naive_fallback() };
    let Ok(tz) = l.timezone.parse::<Tz>() else { return naive_fallback() };
    let Some(dt_utc) = crate::analysis::local_to_utc_in_tz(tz, ndt) else { return naive_fallback() };

    let uh_f = dt_utc.hour() as f64 + dt_utc.minute() as f64 / 60.0 + dt_utc.second() as f64 / 3600.0;
    (dt_utc.year(), dt_utc.month() as i32, dt_utc.day() as i32, uh_f)
}

/// The result of resolving a local birth/event date, time, and location name
/// into an actual UT Julian Day + coordinates — the shared result type for
/// the FFI layer and the daemon's `ResolveLocalDateTime` intent.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedDateTime {
    pub jd_ut: f64,
    pub lat: f64,
    pub lon: f64,
    pub timezone: String,
}

/// Resolves "local calendar date/time at a named location" (e.g. "1998-05-12
/// 05:00" in "Fairfax, VA") into a true UT Julian Day + coordinates, using
/// the location's real IANA timezone from the bundled cities database.
/// Returns `None` if the date/time is invalid or the location can't be
/// found/geocoded.
pub fn resolve_local_datetime(
    year: i32,
    month: u32,
    day: u32,
    hour: u32,
    minute: u32,
    second: u32,
    location_name: &str,
) -> Option<ResolvedDateTime> {
    let ndt = NaiveDate::from_ymd_opt(year, month, day)?.and_hms_opt(hour, minute, second)?;
    let loc = crate::location::find_city(location_name)?;
    let (uy, um, ud, uh_f) = local_ndt_to_utc_components(ndt, Some(&loc));
    let jd_ut = unsafe { swe_julday(uy, um, ud, uh_f, SE_GREG_CAL as i32) };
    Some(ResolvedDateTime { jd_ut, lat: loc.latitude, lon: loc.longitude, timezone: loc.timezone.clone() })
}

fn birth_to_jd_ut(bd: &BirthData, loc: Option<&Location>) -> f64 {
    let date = bd.date;

    // 1. Resolve the time (or default to noon)
    let (h, min, s) = match bd.time {
        BirthTime::Known {
            hour,
            minute,
            second,
        } => (hour, minute, second),
        // For Sunrise / Noon / Unknown, we use 12:00 as a neutral midpoint
        // (Local Mean Time or just 12:00 clock time).
        // If we wanted to be precise about "Sunrise", we'd need to calculate it iteratively.
        // For now, 12:00 is the placeholder.
        BirthTime::Sunrise | BirthTime::Noon | BirthTime::Unknown => (12, 0, 0),
    };

    // 2. Construct a naive date/time
    let ndt = NaiveDateTime::new(
        date,
        NaiveTime::from_hms_opt(h as u32, min as u32, s as u32).unwrap_or_default(),
    );

    // 3. Convert to UTC using the location's timezone (or fall back to
    // treating the input as already UTC).
    let (utc_y, utc_m, utc_d, utc_h_f) = local_ndt_to_utc_components(ndt, loc);

    unsafe { swe_julday(utc_y as i32, utc_m, utc_d, utc_h_f, SE_GREG_CAL as i32) }
}
/// Compute planetary positions (ecliptic + equatorial + longitude speed) for a
/// single JD sequentially in one pass per body using `swe_calc_ecl_eq_ut`.
/// Sequential evaluation warms TLS nutation/obliquity/Earth/Sun on the first
/// body and reuses them across all remaining bodies with zero Rayon overhead.
fn compute_planets_with_speeds(
    jd_ut: f64,
    iflag: int32,
    ctx: &crate::runtime::ExecCtx,
) -> RecoveryResult<Vec<(PlanetPosition, f64)>> {
    let _ctx_planets = ctx.child(crate::runtime::OperationType::ComputePlanets);
    let mut out = Vec::with_capacity(BODY_DEFS.len());
    let mut skipped = Vec::new();

    for body in BODY_DEFS {
        let mut xx_ecl = [0.0f64; 6];
        let mut xx_eq = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];

        let rc = unsafe {
            swe_calc_ecl_eq_ut(
                jd_ut,
                body.ipl as i32,
                iflag,
                xx_ecl.as_mut_ptr(),
                xx_eq.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };

        if rc < 0 {
            let msg = cstr_buf_to_string(&serr);
            let skip_msg = if msg.is_empty() {
                body.name.to_string()
            } else {
                format!("{} ({})", body.name, msg)
            };
            skipped.push(skip_msg);
        } else {
            out.push((
                PlanetPosition {
                    name: body.name,
                    ipl: body.ipl,
                    lon: xx_ecl[0],
                    lat: xx_ecl[1],
                    distance: xx_ecl[2],
                    ra: xx_eq[0],
                    dec: xx_eq[1],
                },
                xx_ecl[3],
            ));
        }
    }

    if out.is_empty() {
        let note = if skipped.is_empty() {
            "Laminar One ephemeris returned no usable data.".to_string()
        } else {
            format!("Laminar One ephemeris skipped: {}", skipped.join(", "))
        };
        return RecoveryResult::Fatal(
            ParabolaError::new(
                ParabolaErrorKind::CalculationError,
                "Could not compute planetary positions",
            )
            .with_detail(&note),
        );
    }

    if !skipped.is_empty() {
        _ctx_planets.record(crate::runtime::Status::Error(format!(
            "Some skipped: {}",
            skipped.join(", ")
        )));
        return RecoveryResult::Recovered {
            data: out,
            note: format!("Skipped failed bodies: {}", skipped.join(", ")),
        };
    }

    _ctx_planets.record(crate::runtime::Status::Ok);
    RecoveryResult::Success(out)
}

/// Compute houses using swe_houses_ex2, if we have both time and location.
///
/// Uses Placidus ('P') for now; easy to parameterize later.
fn compute_houses(
    jd_ut: f64,
    iflag: int32,
    loc: &Location,
    system: HouseSystem,
    ctx: &crate::runtime::ExecCtx,
) -> RecoveryResult<(Option<[f64; 13]>, Option<[f64; 10]>)> {
    let _ctx_houses = ctx.child(crate::runtime::OperationType::ComputeHouses);
    let mut cusps = [0.0f64; 13];
    let mut ascmc = [0.0f64; 10];
    let mut cusp_speed = [0.0f64; 13];
    let mut ascmc_speed = [0.0f64; 10];
    let mut serr = [0 as c_char; 256];

    let rc = unsafe {
        swe_houses_ex2(
            jd_ut,
            iflag,
            loc.latitude,
            loc.longitude,
            system.code(),
            cusps.as_mut_ptr(),
            ascmc.as_mut_ptr(),
            cusp_speed.as_mut_ptr(),
            ascmc_speed.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };

    if rc < 0 {
        let err_msg = format!("Laminar One house error: {}", cstr_buf_to_string(&serr));
        _ctx_houses.record(crate::runtime::Status::Error(err_msg.clone()));
        return RecoveryResult::Fatal(ParabolaError::new(
            ParabolaErrorKind::UpstreamBug,
            &err_msg,
        ));
    }

    _ctx_houses.record(crate::runtime::Status::Ok);
    RecoveryResult::Success((Some(cusps), Some(ascmc)))
}

/// Compute Greenwich Sidereal Time (in radians) for a given UT Julian Day.
pub fn compute_gst(jd_ut: f64) -> f64 {
    let gst_hours = unsafe { swe_sidtime(jd_ut) };
    // Convert hours to radians: hours * 15 degrees/hour * PI/180
    // = hours * (15 * PI / 180) = hours * (PI / 12)
    gst_hours * std::f64::consts::PI / 12.0
}

/// Convert a C char buffer (NUL-terminated) into Rust String.
pub(crate) fn cstr_buf_to_string(buf: &[c_char]) -> String {
    let bytes: Vec<u8> = buf
        .iter()
        .take_while(|&&c| c != 0)
        .map(|&c| c as u8)
        .collect();
    String::from_utf8_lossy(&bytes).to_string()
}

/// True obliquity (with nutation), matching the apparent RA/Dec of the planets.
pub(crate) fn true_obliquity_deg(jd_ut: f64) -> f64 {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    let rc = unsafe {
        swe_calc_ut(
            jd_ut,
            SE_ECL_NUT as i32,
            0,
            xx.as_mut_ptr(),
            serr.as_mut_ptr(),
        )
    };
    if rc >= 0 { xx[0] } else { 23.4392911 }
}

fn ecliptic_to_equatorial_deg(lon_deg: f64, lat_deg: f64, eps_deg: f64) -> (f64, f64) {
    let lon = lon_deg.to_radians();
    let lat = lat_deg.to_radians();
    let eps = eps_deg.to_radians();

    let x = lat.cos() * lon.cos();
    let y = lat.cos() * lon.sin();
    let z = lat.sin();

    let x_eq = x;
    let y_eq = y * eps.cos() - z * eps.sin();
    let z_eq = y * eps.sin() + z * eps.cos();

    let ra = y_eq.atan2(x_eq).to_degrees().rem_euclid(360.0);
    let dec = z_eq.asin().to_degrees();
    (ra, dec)
}

fn body_state_from_ecliptic_with_ayanamsa(
    name: impl Into<String>,
    lon: f64,
    lat: f64,
    dist: f64,
    eps_deg: f64,
    ayanamsa_deg: f64,
) -> BodyState {
    let normalized_lon = lon.rem_euclid(360.0);
    let tropical_lon = (normalized_lon + ayanamsa_deg).rem_euclid(360.0);
    let (ra, dec) = ecliptic_to_equatorial_deg(tropical_lon, lat, eps_deg);
    BodyState {
        name: name.into(),
        lon: normalized_lon,
        lat,
        dist,
        speed: 0.0,
        ra,
        dec,
        position: ZodiacPosition::from_lon(normalized_lon),
    }
}

#[allow(dead_code)]
fn body_state_from_ecliptic(
    name: impl Into<String>,
    lon: f64,
    lat: f64,
    dist: f64,
    eps_deg: f64,
) -> BodyState {
    body_state_from_ecliptic_with_ayanamsa(name, lon, lat, dist, eps_deg, 0.0)
}

fn ecliptic_to_cartesian(lon_deg: f64, lat_deg: f64) -> (f64, f64, f64) {
    let lon = lon_deg.to_radians();
    let lat = lat_deg.to_radians();
    let x = lat.cos() * lon.cos();
    let y = lat.cos() * lon.sin();
    let z = lat.sin();
    (x, y, z)
}

fn cartesian_to_lon_lat(x: f64, y: f64, z: f64) -> (f64, f64) {
    let lon = y.atan2(x).to_degrees().rem_euclid(360.0);
    let r = (x * x + y * y + z * z).sqrt();
    if r == 0.0 {
        (lon, 0.0)
    } else {
        let lat = (z / r).asin().to_degrees();
        (lon, lat)
    }
}

fn midpoint_lon_lat(lon_a: f64, lat_a: f64, lon_b: f64, lat_b: f64) -> (f64, f64) {
    let (ax, ay, az) = ecliptic_to_cartesian(lon_a, lat_a);
    let (bx, by, bz) = ecliptic_to_cartesian(lon_b, lat_b);
    let x = ax + bx;
    let y = ay + by;
    let z = az + bz;
    if x == 0.0 && y == 0.0 && z == 0.0 {
        let lon = midpoint_longitude(lon_a, lon_b);
        let lat = (lat_a + lat_b) / 2.0;
        (lon, lat)
    } else {
        cartesian_to_lon_lat(x, y, z)
    }
}

fn midpoint_longitude(a: f64, b: f64) -> f64 {
    let mut diff = (b - a).rem_euclid(360.0);
    if diff > 180.0 {
        diff -= 360.0;
    }
    (a + diff / 2.0).rem_euclid(360.0)
}

fn compute_midpoint_states(planets: &[PlanetPosition], eps_deg: f64) -> Vec<BodyState> {
    let mut out = Vec::new();
    for i in 0..planets.len() {
        for j in (i + 1)..planets.len() {
            let p1 = &planets[i];
            let p2 = &planets[j];
            let (lon, lat) = midpoint_lon_lat(p1.lon, p1.lat, p2.lon, p2.lat);
            let dist = (p1.distance + p2.distance) / 2.0;
            let name = format!("Midpoint({}/{})", p1.name, p2.name);
            out.push(body_state_from_ecliptic(name, lon, lat, dist, eps_deg));
        }
    }
    out
}

// ─────────────────────────────────────────────────────────────
// EXISTING LAMINAR-ONE OPS (unchanged)
// ─────────────────────────────────────────────────────────────

pub fn handle_list() -> RecoveryResult<()> {
    println!("Available operations:");
    for (name, id) in fnlookup::NAME_TO_ID {
        println!("  {:5} → {}", id, name);
    }
    RecoveryResult::Success(())
}

pub fn handle_find(name: &str) -> RecoveryResult<()> {
    match fnlookup::id_for_name(name) {
        Some(id) => println!("{} → {}", name, id),
        None => eprintln!("No such function: {}", name),
    }
    RecoveryResult::Success(())
}

pub fn handle_info(id: u16) -> RecoveryResult<()> {
    match FnId::try_from(id) {
        Ok(fid) => println!("{:?} = {}", fid, id),
        Err(_) => eprintln!("No function with ID {}", id),
    }
    RecoveryResult::Success(())
}
