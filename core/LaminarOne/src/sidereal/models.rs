//! Core astronomical data structures, unit helpers, and error types for `laminar_one::sidereal`.
//!
//! All angular quantities inside this module use **radians** (`f64`), and all
//! astronomical epochs use a two-part [`JulianDate`] (`day + fraction`) to avoid
//! precision loss across deep-time intervals.

use serde::{Deserialize, Serialize};
use std::ffi::CStr;
use std::fmt;
use std::os::raw::c_char;

use crate::bindings::{swe_deltat_ex, swe_version, SEFLG_SWIEPH};

/// Arcseconds to radians conversion factor (`pi / (180 * 3600)`).
pub const ARCSEC_TO_RAD: f64 = std::f64::consts::PI / (180.0 * 3600.0);
/// Radians to arcseconds conversion factor.
pub const RAD_TO_ARCSEC: f64 = (180.0 * 3600.0) / std::f64::consts::PI;
/// Degrees to radians conversion factor.
pub const DEG_TO_RAD: f64 = std::f64::consts::PI / 180.0;
/// Radians to degrees conversion factor.
pub const RAD_TO_DEG: f64 = 180.0 / std::f64::consts::PI;
/// Two pi (`2 * pi`) radians per full circle.
pub const TWO_PI: f64 = 2.0 * std::f64::consts::PI;
/// Julian Days per Julian century.
pub const DAYS_PER_JULIAN_CENTURY: f64 = 36525.0;
/// Julian Days per Julian year.
pub const DAYS_PER_JULIAN_YEAR: f64 = 365.25;
/// Standard epoch J2000.0 in Julian Days (`2451545.0`).
pub const JD_J2000: f64 = 2451545.0;
/// Standard Besselian epoch B1950.0 in Julian Days (`2433282.42345905`).
pub const JD_B1950: f64 = 2433282.42345905;
/// Standard epoch J1900.0 in Julian Days (`2415020.0`).
pub const JD_J1900: f64 = 2415020.0;
/// IAU Resolution B2 (2016) parsecs-to-AU ratio (`648000 / pi`).
pub const PARSEC_TO_AU: f64 = 648000.0 / std::f64::consts::PI;

/// Normalizes an angle in radians to `[0, 2π)`.
#[inline]
pub fn normalize_rad(mut angle: f64) -> f64 {
    if !angle.is_finite() {
        return angle;
    }
    angle %= TWO_PI;
    if angle < 0.0 {
        angle += TWO_PI;
    }
    if angle >= TWO_PI || (TWO_PI - angle).abs() < 1e-15 {
        angle = 0.0;
    }
    angle
}

/// Computes the shortest signed angular difference `a - b` in `(-π, π]` (radians).
#[inline]
pub fn signed_angle_diff_rad(a: f64, b: f64) -> f64 {
    let mut d = (a - b) % TWO_PI;
    if d <= -std::f64::consts::PI {
        d += TWO_PI;
    } else if d > std::f64::consts::PI {
        d -= TWO_PI;
    }
    d
}

/// Normalizes an angle in degrees to `[0, 360)`.
#[inline]
pub fn normalize_deg(mut deg: f64) -> f64 {
    if !deg.is_finite() {
        return deg;
    }
    deg %= 360.0;
    if deg < 0.0 {
        deg += 360.0;
    }
    if deg >= 360.0 || (360.0 - deg).abs() < 1e-13 {
        deg = 0.0;
    }
    deg
}

/// Two-part Julian Date preserving sub-microsecond resolution across multi-millennia epochs.
///
/// The mathematical instant represented is `day + fraction`. Keeping the large integer/half-day
/// component in `day` and the small offset in `fraction` avoids catastrophic cancellation when
/// subtracting `J2000.0` or differentiating velocities.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JulianDate {
    pub day: f64,
    pub fraction: f64,
}

impl JulianDate {
    /// Constructs a canonical two-part `JulianDate` with `day` at an exact integer/half-day
    /// boundary when finite.
    pub fn new(day: f64, fraction: f64) -> Self {
        if !day.is_finite() || !fraction.is_finite() {
            return Self { day, fraction };
        }
        let d_int = day.trunc();
        let mut frac = (day - d_int) + fraction;
        let carry = frac.round();
        let day_norm = d_int + carry;
        frac -= carry;
        Self {
            day: day_norm,
            fraction: frac,
        }
    }

    /// Splits a single scalar Julian Date into two parts.
    #[inline]
    pub fn from_f64(jd: f64) -> Self {
        Self::new(jd, 0.0)
    }

    /// Recombines the two parts into a single `f64` for C API interop.
    #[inline]
    pub fn to_f64(self) -> f64 {
        self.day + self.fraction
    }

    /// Standard epoch J2000.0 (`2451545.0`).
    #[inline]
    pub const fn j2000() -> Self {
        Self {
            day: JD_J2000,
            fraction: 0.0,
        }
    }

    /// Standard Besselian epoch B1950.0 (`2433282.42345905`).
    #[inline]
    pub const fn b1950() -> Self {
        Self {
            day: 2433282.0,
            fraction: 0.42345905,
        }
    }

    /// Standard epoch J1900.0 (`2415020.0`).
    #[inline]
    pub const fn j1900() -> Self {
        Self {
            day: JD_J1900,
            fraction: 0.0,
        }
    }

    /// Computes Julian centuries `T` elapsed since `J2000.0` while preserving split precision.
    #[inline]
    pub fn julian_centuries_j2000(self) -> f64 {
        ((self.day - JD_J2000) + self.fraction) / DAYS_PER_JULIAN_CENTURY
    }

    /// Computes exact day difference `self - other`.
    #[inline]
    pub fn diff_days(self, other: Self) -> f64 {
        (self.day - other.day) + (self.fraction - other.fraction)
    }

    /// Returns a human-approximate Gregorian/Julian year relative to J2000 (`2000.0 + diff / 365.25`).
    #[inline]
    pub fn approx_julian_year(self) -> f64 {
        2000.0 + ((self.day - JD_J2000) + self.fraction) / DAYS_PER_JULIAN_YEAR
    }

    /// Builds a `JulianDate` from an approximate Julian year (`2000.0 -> J2000.0`).
    #[inline]
    pub fn from_julian_year(year: f64) -> Self {
        let delta_days = (year - 2000.0) * DAYS_PER_JULIAN_YEAR;
        Self::new(JD_J2000, delta_days)
    }

    /// Evaluates legacy ephemeris Delta-T (`TT - UT`) in days at this epoch.
    pub fn delta_t_days(self) -> f64 {
        let mut serr = [0 as c_char; 256];
        unsafe { swe_deltat_ex(self.to_f64(), SEFLG_SWIEPH as i32, serr.as_mut_ptr()) }
    }

    /// Converts a UT `JulianDate` to Terrestrial Time (`TT = UT + DeltaT`).
    pub fn ut_to_tt(self) -> Self {
        let dt = self.delta_t_days();
        Self::new(self.day, self.fraction + dt)
    }

    /// Converts a Terrestrial Time `JulianDate` to Universal Time (`UT = TT - DeltaT`).
    pub fn tt_to_ut(self) -> Self {
        let dt = self.delta_t_days();
        Self::new(self.day, self.fraction - dt)
    }

    /// Returns whether both components are finite.
    #[inline]
    pub fn is_finite(self) -> bool {
        self.day.is_finite() && self.fraction.is_finite()
    }
}

impl Default for JulianDate {
    fn default() -> Self {
        Self::j2000()
    }
}

/// Time scale interpretation of an input [`JulianDate`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum TimeScale {
    /// Universal Time (`UT1` / `UT`).
    #[default]
    Ut,
    /// Terrestrial Time (`TT` / `ET`).
    Tt,
}

/// Spherical celestial coordinates with angles in **radians** and radial distance in AU.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SphericalPosition {
    /// Longitude / right ascension in radians `[0, 2π)`.
    pub longitude: f64,
    /// Latitude / declination in radians `[-π/2, π/2]`.
    pub latitude: f64,
    /// Radial distance (AU, or `1.0` on the celestial unit sphere).
    pub distance: f64,
}

impl SphericalPosition {
    /// Creates a normalized spherical coordinate from radian components.
    pub fn new(longitude_rad: f64, latitude_rad: f64, distance: f64) -> Result<Self, SiderealError> {
        if !longitude_rad.is_finite() || !latitude_rad.is_finite() || !distance.is_finite() {
            return Err(SiderealError::InvalidCoordinates(
                "Spherical coordinates contain non-finite value".to_string(),
            ));
        }
        if distance < 0.0 {
            return Err(SiderealError::InvalidCoordinates(format!(
                "Negative distance {distance} is invalid"
            )));
        }
        let half_pi = std::f64::consts::FRAC_PI_2;
        if latitude_rad.abs() > half_pi + 1e-12 {
            return Err(SiderealError::InvalidCoordinates(format!(
                "Latitude {latitude_rad} rad exceeds ±π/2"
            )));
        }
        Ok(Self {
            longitude: normalize_rad(longitude_rad),
            latitude: latitude_rad.clamp(-half_pi, half_pi),
            distance,
        })
    }

    /// Boundary helper converting `(lon_deg, lat_deg, distance_au)` into internal radians.
    pub fn from_degrees(lon_deg: f64, lat_deg: f64, distance: f64) -> Result<Self, SiderealError> {
        Self::new(lon_deg * DEG_TO_RAD, lat_deg * DEG_TO_RAD, distance)
    }

    /// Boundary helper returning `(lon_deg, lat_deg, distance_au)`.
    #[inline]
    pub fn to_degrees(self) -> (f64, f64, f64) {
        (
            normalize_deg(self.longitude * RAD_TO_DEG),
            self.latitude * RAD_TO_DEG,
            self.distance,
        )
    }

    /// Angular separation (radians) between two directions via Haversine/Vincenty formula.
    pub fn angular_separation(self, other: Self) -> f64 {
        let dlon = other.longitude - self.longitude;
        let cos_d = other.latitude.cos();
        let sin_d = other.latitude.sin();
        let cos_s = self.latitude.cos();
        let sin_s = self.latitude.sin();
        let x = cos_s * sin_d - sin_s * cos_d * dlon.cos();
        let y = cos_d * dlon.sin();
        let z = sin_s * sin_d + cos_s * cos_d * dlon.cos();
        (x * x + y * y).sqrt().atan2(z)
    }
}

/// Full spherical state preserving position and time-derivatives (`rad/day`, `AU/day`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SphericalState {
    pub position: SphericalPosition,
    /// Longitudinal velocity in `rad/day`.
    pub lon_speed: f64,
    /// Latitudinal velocity in `rad/day`.
    pub lat_speed: f64,
    /// Radial velocity in `AU/day`.
    pub dist_speed: f64,
}

impl SphericalState {
    /// Boundary constructor from degrees and `deg/day` speeds.
    pub fn from_degrees(
        lon_deg: f64,
        lat_deg: f64,
        distance: f64,
        lon_speed_deg_day: f64,
        lat_speed_deg_day: f64,
        dist_speed_au_day: f64,
    ) -> Result<Self, SiderealError> {
        if !lon_speed_deg_day.is_finite()
            || !lat_speed_deg_day.is_finite()
            || !dist_speed_au_day.is_finite()
        {
            return Err(SiderealError::InvalidCoordinates(
                "Spherical velocity contains non-finite value".to_string(),
            ));
        }
        Ok(Self {
            position: SphericalPosition::from_degrees(lon_deg, lat_deg, distance)?,
            lon_speed: lon_speed_deg_day * DEG_TO_RAD,
            lat_speed: lat_speed_deg_day * DEG_TO_RAD,
            dist_speed: dist_speed_au_day,
        })
    }

    /// Boundary extractor returning `(lon_deg, lat_deg, dist, lon_speed_deg_day, lat_speed_deg_day, dist_speed)`.
    #[inline]
    pub fn to_degrees(self) -> [f64; 6] {
        let (lon, lat, dist) = self.position.to_degrees();
        [
            lon,
            lat,
            dist,
            self.lon_speed * RAD_TO_DEG,
            self.lat_speed * RAD_TO_DEG,
            self.dist_speed,
        ]
    }
}

/// Rectangular 3D Cartesian position vector (AU or dimensionless unit sphere).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CartesianPosition {
    pub x: f64,
    pub y: f64,
    pub z: f64,
}

impl CartesianPosition {
    /// Euclidean norm `||v||_2`.
    #[inline]
    pub fn norm(self) -> f64 {
        (self.x * self.x + self.y * self.y + self.z * self.z).sqrt()
    }

    /// Dot product `a · b`.
    #[inline]
    pub fn dot(self, rhs: Self) -> f64 {
        self.x * rhs.x + self.y * rhs.y + self.z * rhs.z
    }

    /// Cross product `a × b`.
    #[inline]
    pub fn cross(self, rhs: Self) -> Self {
        Self {
            x: self.y * rhs.z - self.z * rhs.y,
            y: self.z * rhs.x - self.x * rhs.z,
            z: self.x * rhs.y - self.y * rhs.x,
        }
    }

    /// Returns a unit vector along `self`, or `Err` if zero/non-finite.
    pub fn normalized(self) -> Result<Self, SiderealError> {
        if !self.x.is_finite() || !self.y.is_finite() || !self.z.is_finite() {
            return Err(SiderealError::InvalidCoordinates(
                "Cartesian vector contains non-finite component".to_string(),
            ));
        }
        let n = self.norm();
        if n <= 1e-18 {
            return Err(SiderealError::InvalidCoordinates(
                "Cannot normalize near-zero Cartesian vector".to_string(),
            ));
        }
        Ok(Self {
            x: self.x / n,
            y: self.y / n,
            z: self.z / n,
        })
    }
}

/// Full 6D Cartesian state `(position AU, velocity AU/day)`.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CartesianState {
    pub position: CartesianPosition,
    pub vx: f64,
    pub vy: f64,
    pub vz: f64,
}

/// Numerical comparison delta between two sidereal configurations (all angles in **radians**).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SiderealDifference {
    /// Shortest signed longitudinal difference `b.lon - a.lon` in `(-π, π]` (radians).
    pub longitude_delta: f64,
    /// Latitudinal difference `b.lat - a.lat` in radians.
    pub latitude_delta: f64,
    /// Longitudinal speed difference `b.lon_speed - a.lon_speed` in `rad/day`.
    pub speed_delta: f64,
    /// True 3D spherical angular separation on the sky in radians `[0, π]`.
    pub angular_separation: f64,
}

impl SiderealDifference {
    #[inline]
    pub fn longitude_delta_deg(self) -> f64 {
        self.longitude_delta * RAD_TO_DEG
    }

    #[inline]
    pub fn latitude_delta_arcsec(self) -> f64 {
        self.latitude_delta * RAD_TO_ARCSEC
    }

    #[inline]
    pub fn angular_separation_arcsec(self) -> f64 {
        self.angular_separation * RAD_TO_ARCSEC
    }
}

/// 27-Nakshatra + Pada metadata derived strictly from a coherent sidereal longitude.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NakshatraInfo {
    /// 0-based Nakshatra index (`0..=26`).
    pub index: u8,
    /// Traditional Nakshatra name (`Ashwini`..`Revati`).
    pub name: String,
    /// Quarter (`1..=4`).
    pub pada: u8,
    /// Vimshottari ruler name (`Ketu`, `Venus`, `Sun`, `Moon`, `Mars`, `Rahu`, `Jupiter`, `Saturn`, `Mercury`).
    pub lord: String,
    /// Degrees elapsed inside this `13°20'` Nakshatra span.
    pub deg_in_nakshatra: f64,
}

const NAKSHATRA_NAMES: [&str; 27] = [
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

const VIMSHOTTARI_LORDS: [&str; 9] = [
    "Ketu", "Venus", "Sun", "Moon", "Mars", "Rahu", "Jupiter", "Saturn", "Mercury",
];

/// Computes 27-Nakshatra + Pada metadata from a sidereal longitude in radians.
pub fn nakshatra_from_sidereal_lon_rad(lon_rad: f64) -> NakshatraInfo {
    let (idx_u8, pada, offset) = crate::geom::AngleDeg::new(lon_rad * RAD_TO_DEG).nakshatra_pada();
    let idx = idx_u8 as usize;
    NakshatraInfo {
        index: idx_u8,
        name: NAKSHATRA_NAMES[idx].to_string(),
        pada,
        lord: VIMSHOTTARI_LORDS[idx % 9].to_string(),
        deg_in_nakshatra: offset,
    }
}

/// Returns the LaminarOne runtime ephemeris version string.
pub fn swiss_ephemeris_version() -> String {
    let mut buf = [0 as c_char; 64];
    unsafe {
        swe_version(buf.as_mut_ptr());
        CStr::from_ptr(buf.as_ptr()).to_string_lossy().into_owned()
    }
}

/// Explicit errors returned by the Laminar One sidereal engine (never silently falls back).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", content = "detail", rename_all = "camelCase")]
pub enum SiderealError {
    UnsupportedEpoch(String),
    InvalidConfiguration(String),
    IncompatibleModels(String),
    MissingStellarReference(String),
    NumericalInstability(String),
    InvalidCoordinates(String),
    FrameConversionFailure(String),
    EphemerisFailure(String),
}

impl fmt::Display for SiderealError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::UnsupportedEpoch(m) => write!(f, "Unsupported epoch: {m}"),
            Self::InvalidConfiguration(m) => write!(f, "Invalid sidereal configuration: {m}"),
            Self::IncompatibleModels(m) => write!(f, "Incompatible astronomical models: {m}"),
            Self::MissingStellarReference(m) => write!(f, "Missing stellar reference: {m}"),
            Self::NumericalInstability(m) => write!(f, "Numerical instability: {m}"),
            Self::InvalidCoordinates(m) => write!(f, "Invalid coordinates: {m}"),
            Self::FrameConversionFailure(m) => write!(f, "Reference frame conversion failed: {m}"),
            Self::EphemerisFailure(m) => write!(f, "Ephemeris calculation error: {m}"),
        }
    }
}

impl std::error::Error for SiderealError {}
