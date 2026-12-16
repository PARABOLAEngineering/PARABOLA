//! Clean-room C ABI & Rust bindings surface matching LaminarOne's public API (`Apache-2.0`).
//!
//! All numeric constants, typedefs, and exported `swe_*` / `swi_*` functions are pure-Rust
//! native implementations with zero C/C++ compilation units.

#![allow(non_camel_case_types)]
#![allow(non_upper_case_globals)]
#![allow(dead_code)]

use std::os::raw::{c_char, c_double, c_int, c_short, c_uchar, c_uint, c_ushort};

pub type int32 = c_int;
pub type uint32 = c_uint;
pub type int64 = i64;
pub type int16 = c_short;
pub type REAL8 = c_double;
pub type INT4 = c_int;
pub type UINT4 = c_uint;
pub type AS_BOOL = c_int;
pub type UINT2 = c_ushort;
pub type UCHAR = c_uchar;
pub type centisec = c_int;
pub type CChar = c_char;

// ---------------------------------------------------------------------------
// Calendar & Horizon Transform Constants
// ---------------------------------------------------------------------------

pub const SE_JUL_CAL: u32 = 0;
pub const SE_GREG_CAL: u32 = 1;

pub const SE_ECL2HOR: u32 = 0;
pub const SE_EQU2HOR: u32 = 1;

pub const SE_TRUE_TO_APP: u32 = 0;
pub const SE_APP_TO_TRUE: u32 = 1;

// ---------------------------------------------------------------------------
// Planet / Body Identifiers
// ---------------------------------------------------------------------------

pub const SE_ECL_NUT: i32 = -1;
pub const SE_SUN: u32 = 0;
pub const SE_MOON: u32 = 1;
pub const SE_MERCURY: u32 = 2;
pub const SE_VENUS: u32 = 3;
pub const SE_MARS: u32 = 4;
pub const SE_JUPITER: u32 = 5;
pub const SE_SATURN: u32 = 6;
pub const SE_URANUS: u32 = 7;
pub const SE_NEPTUNE: u32 = 8;
pub const SE_PLUTO: u32 = 9;
pub const SE_MEAN_NODE: u32 = 10;
pub const SE_TRUE_NODE: u32 = 11;
pub const SE_MEAN_APOG: u32 = 12;
pub const SE_OSCU_APOG: u32 = 13;
pub const SE_EARTH: u32 = 14;
pub const SE_CHIRON: u32 = 15;
pub const SE_PHOLUS: u32 = 16;
pub const SE_CERES: u32 = 17;
pub const SE_PALLAS: u32 = 18;
pub const SE_JUNO: u32 = 19;
pub const SE_VESTA: u32 = 20;
pub const SE_INTP_APOG: u32 = 21;
pub const SE_INTP_PERG: u32 = 22;
pub const SE_NPLANETS: u32 = 23;

pub const SE_FICT_OFFSET: u32 = 40;
pub const SE_FICT_OFFSET_1: u32 = 39;
pub const SE_CUPIDO: u32 = 40;
pub const SE_HADES: u32 = 41;
pub const SE_ZEUS: u32 = 42;
pub const SE_KRONOS: u32 = 43;
pub const SE_APOLLON: u32 = 44;
pub const SE_ADMETOS: u32 = 45;
pub const SE_VULKANUS: u32 = 46;
pub const SE_POSEIDON: u32 = 47;
pub const SE_ISIS: u32 = 48;
pub const SE_NIBIRU: u32 = 49;
pub const SE_HARRINGTON: u32 = 50;
pub const SE_LEVERRIER: u32 = 51;
pub const SE_ADAMS: u32 = 52;
pub const SE_LOWELL: u32 = 53;
pub const SE_PICKERING: u32 = 54;
pub const SE_VULCAN: u32 = 55;
pub const SE_WHITE_MOON: u32 = 56;
pub const SE_PROSERPINA: u32 = 57;
pub const SE_WALDEMATH: u32 = 58;

pub const SE_AST_OFFSET: u32 = 10_000;
pub const SE_FIXSTAR: i32 = -10;

// ---------------------------------------------------------------------------
// Calculation Flags (`SEFLG_*`)
// ---------------------------------------------------------------------------

pub const SEFLG_JPLEPH: u32 = 1;
pub const SEFLG_SWIEPH: u32 = 2;
/// Swiss Ephemeris 3 removed the Moshier ephemeris; the constant is an alias
/// of [`SEFLG_SWIEPH`]. Programs passing the historic raw value `4` are mapped
/// to `SEFLG_SWIEPH` by [`normalize_ephe_flag`].
pub const SEFLG_MOSEPH: u32 = SEFLG_SWIEPH;
pub(crate) const SEFLG_MOSEPH_LEGACY_BIT: u32 = 4;
pub(crate) const SEFLG_EPHE_FLAGS: u32 =
    SEFLG_JPLEPH | SEFLG_SWIEPH | SEFLG_MOSEPH_LEGACY_BIT;

/// Accepts the historic SE2 value `4` for `SEFLG_MOSEPH` on any public entry
/// point and turns it into the SE3 `SEFLG_SWIEPH` bit.
#[inline]
pub(crate) fn normalize_ephe_flag(iflag: i32) -> i32 {
    let f = iflag as u32;
    if (f & SEFLG_MOSEPH_LEGACY_BIT) != 0 {
        ((f & !SEFLG_MOSEPH_LEGACY_BIT) | SEFLG_SWIEPH) as i32
    } else {
        iflag
    }
}
pub const SEFLG_HELCTR: u32 = 8;
pub const SEFLG_TRUEPOS: u32 = 16;
pub const SEFLG_J2000: u32 = 32;
pub const SEFLG_NONUT: u32 = 64;
pub const SEFLG_SPEED3: u32 = 128;
pub const SEFLG_SPEED: u32 = 256;
pub const SEFLG_NOGDEFL: u32 = 512;
pub const SEFLG_NOABERR: u32 = 1024;
pub const SEFLG_ASTROMETRIC: u32 = SEFLG_NOABERR | SEFLG_NOGDEFL;
pub const SEFLG_EQUATORIAL: u32 = 2048;
pub const SEFLG_XYZ: u32 = 4096;
pub const SEFLG_RADIANS: u32 = 8192;
pub const SEFLG_BARYCTR: u32 = 16384;
pub const SEFLG_TOPOCTR: u32 = 32768;
pub const SEFLG_SIDEREAL: u32 = 65536;
pub const SEFLG_ICRS: u32 = 131_072;
pub const SEFLG_DPSIDEPS_1980: u32 = 262_144;
pub const SEFLG_JPLHOR: u32 = SEFLG_DPSIDEPS_1980;
pub const SEFLG_JPLHOR_APPROX: u32 = 524_288;
pub const SEFLG_CENTER_BODY: u32 = 1_048_576;

// ---------------------------------------------------------------------------
// Astronomical Model Codes (`SEMOD_*`, black-box verified)
// ---------------------------------------------------------------------------

pub const SEMOD_DELTAT_STEPHENSON_MORRISON_1984: u32 = 1;
/// Stephenson (1997), *Historical Eclipses and Earth's Rotation* (50-year table).
pub const SEMOD_DELTAT_STEPHENSON_1997: u32 = 2;
/// Morrison & Stephenson (2004), J. Hist. Astron. 35, 327 (century table).
pub const SEMOD_DELTAT_MORRISON_STEPHENSON_2004: u32 = 3;
pub const SEMOD_DELTAT_ESPENAK_MEEUS_2006: u32 = 4;
/// Former (mis)labels of codes 2 and 3, kept for source compatibility.
pub const SEMOD_DELTAT_BORKOWSKI: u32 = SEMOD_DELTAT_STEPHENSON_1997;
pub const SEMOD_DELTAT_STEPHENSON_MORRISON_1997: u32 = SEMOD_DELTAT_MORRISON_STEPHENSON_2004;
pub const SEMOD_DELTAT_STEPHENSON_ETC_2016: u32 = 5;
/// Morrison, Stephenson, Hohenkerk & Zawilski (2021) "Addendum 2020" spline.
/// This is Swiss Ephemeris 2.10.04's `SEMOD_DELTAT_STEPHENSON_ETC_2020`; the
/// `MORRISON_ETC_2021` spelling is the older internal name for the same code.
pub const SEMOD_DELTAT_STEPHENSON_ETC_2020: u32 = 6;
pub const SEMOD_DELTAT_MORRISON_ETC_2021: u32 = SEMOD_DELTAT_STEPHENSON_ETC_2020;
pub const SEMOD_DELTAT_DEFAULT: u32 = SEMOD_DELTAT_STEPHENSON_ETC_2020;

pub const SEMOD_PREC_IAU_1976: u32 = 1;
pub const SEMOD_PREC_LASKAR_1986: u32 = 2;
pub const SEMOD_PREC_BRETAGNON_2003: u32 = 5;
pub const SEMOD_PREC_IAU_2000: u32 = 6;
pub const SEMOD_PREC_IAU_2006: u32 = 8;
pub const SEMOD_PREC_VONDRAK_2011: u32 = 9;
pub const SEMOD_PREC_OWEN_1990: u32 = 10;
pub const SEMOD_PREC_NEWCOMB: u32 = 11;
pub const SEMOD_PREC_DEFAULT: u32 = SEMOD_PREC_VONDRAK_2011;

pub const SEMOD_NUT_IAU_1980: u32 = 1;
pub const SEMOD_NUT_IAU_2000A: u32 = 3;
pub const SEMOD_NUT_IAU_2000B: u32 = 4;
pub const SEMOD_NUT_DEFAULT: u32 = SEMOD_NUT_IAU_2000B;

pub const SEMOD_BIAS_NONE: u32 = 1;
pub const SEMOD_BIAS_IAU2000: u32 = 2;
pub const SEMOD_BIAS_IAU2006: u32 = 3;
pub const SEMOD_BIAS_DEFAULT: u32 = SEMOD_BIAS_IAU2006;

pub const SEMOD_SIDT_IAU_1976: u32 = 1;
pub const SEMOD_SIDT_IAU_2006: u32 = 2;
pub const SEMOD_SIDT_LONGTERM: u32 = 3;
pub const SEMOD_SIDT_DEFAULT: u32 = SEMOD_SIDT_LONGTERM;

// ---------------------------------------------------------------------------
// Sidereal Ayanamsha Modes & Projection Bits (`SE_SIDM_*`, `SE_SIDBIT_*`)
// ---------------------------------------------------------------------------

pub const SE_SIDM_FAGAN_BRADLEY: u32 = 0;
pub const SE_SIDM_LAHIRI: u32 = 1;
pub const SE_SIDM_DELUCE: u32 = 2;
pub const SE_SIDM_RAMAN: u32 = 3;
pub const SE_SIDM_USHASHASHI: u32 = 4;
pub const SE_SIDM_KRISHNAMURTI: u32 = 5;
pub const SE_SIDM_DJWHAL_KHUL: u32 = 6;
pub const SE_SIDM_YUKTESHWAR: u32 = 7;
pub const SE_SIDM_JN_BHASIN: u32 = 8;
pub const SE_SIDM_BABYL_KUGLER1: u32 = 9;
pub const SE_SIDM_BABYL_KUGLER2: u32 = 10;
pub const SE_SIDM_BABYL_KUGLER3: u32 = 11;
pub const SE_SIDM_BABYL_HUBER: u32 = 12;
pub const SE_SIDM_BABYL_ETPSC: u32 = 13;
pub const SE_SIDM_ALDEBARAN_15TAU: u32 = 14;
pub const SE_SIDM_HIPPARCHOS: u32 = 15;
pub const SE_SIDM_SASSANIAN: u32 = 16;
pub const SE_SIDM_GALCENT_0SAG: u32 = 17;
pub const SE_SIDM_J2000: u32 = 18;
pub const SE_SIDM_J1900: u32 = 19;
pub const SE_SIDM_B1950: u32 = 20;
pub const SE_SIDM_SURYASIDDHANTA: u32 = 21;
pub const SE_SIDM_SURYASIDDHANTA_MSUN: u32 = 22;
pub const SE_SIDM_ARYABHATA: u32 = 23;
pub const SE_SIDM_ARYABHATA_MSUN: u32 = 24;
pub const SE_SIDM_SS_REVATI: u32 = 25;
pub const SE_SIDM_SS_CITRA: u32 = 26;
pub const SE_SIDM_TRUE_CITRA: u32 = 27;
pub const SE_SIDM_TRUE_REVATI: u32 = 28;
pub const SE_SIDM_TRUE_PUSHYA: u32 = 29;
pub const SE_SIDM_GALCENT_RGILBRAND: u32 = 30;
pub const SE_SIDM_GALEQU_IAU1958: u32 = 31;
pub const SE_SIDM_GALEQU_TRUE: u32 = 32;
pub const SE_SIDM_GALEQU_MULA: u32 = 33;
pub const SE_SIDM_GALALIGN_MARDYKS: u32 = 34;
pub const SE_SIDM_TRUE_MULA: u32 = 35;
pub const SE_SIDM_GALCENT_MULA_WILHELM: u32 = 36;
pub const SE_SIDM_ARYABHATA_522: u32 = 37;
pub const SE_SIDM_BABYL_BRITTON: u32 = 38;
pub const SE_SIDM_TRUE_SHEORAN: u32 = 39;
pub const SE_SIDM_GALCENT_COCHRANE: u32 = 40;
pub const SE_SIDM_GALEQU_FIORENZA: u32 = 41;
pub const SE_SIDM_VALENS_MOON: u32 = 42;
pub const SE_SIDM_LAHIRI_1940: u32 = 43;
pub const SE_SIDM_LAHIRI_VP285: u32 = 44;
pub const SE_SIDM_KRISHNAMURTI_VP291: u32 = 45;
pub const SE_SIDM_LAHIRI_ICRC: u32 = 46;
pub const SE_SIDM_USER: u32 = 255;
/// Parabola extension modes (outside the 0..=46 interoperability range, so they never collide).
/// Rohini-paksha (Jagannatha Hora 7.63): Aldebaran held at 16°40' Taurus.
pub const PB_SIDM_ROHINI_PAKSHA: u32 = 100;
/// Dulakara: ayanamsha zero in 232 CE.
pub const PB_SIDM_DULAKARA: u32 = 101;

pub const SE_SIDBIT_ECL_T0: u32 = 256;
pub const SE_SIDBIT_SSY_PLANE: u32 = 512;
pub const SE_SIDBIT_USER_UT: u32 = 1024;
pub const SE_SIDBIT_ECL_DATE: u32 = 2048;
pub const SE_SIDBIT_NO_PREC_OFFSET: u32 = 4096;

// ---------------------------------------------------------------------------
// Node/Apogee Method Bits, Eclipses, & Rise/Transit Flags
// ---------------------------------------------------------------------------

pub const SE_NODBIT_MEAN: u32 = 1;
pub const SE_NODBIT_OSCU: u32 = 2;
pub const SE_NODBIT_OSCU_BAR: u32 = 4;
pub const SE_NODBIT_FOPOINT: u32 = 256;

pub const SE_ECL_CENTRAL: u32 = 1;
pub const SE_ECL_NONCENTRAL: u32 = 2;
pub const SE_ECL_TOTAL: u32 = 4;
pub const SE_ECL_ANNULAR: u32 = 8;
pub const SE_ECL_PARTIAL: u32 = 16;
pub const SE_ECL_ANNULAR_TOTAL: u32 = 32;
pub const SE_ECL_PENUMBRAL: u32 = 64;
pub const SE_ECL_VISIBLE: u32 = 128;
pub const SE_ECL_MAX_VISIBLE: u32 = 256;
pub const SE_ECL_1ST_VISIBLE: u32 = 512;
pub const SE_ECL_2ND_VISIBLE: u32 = 1024;
pub const SE_ECL_3RD_VISIBLE: u32 = 2048;
pub const SE_ECL_4TH_VISIBLE: u32 = 4096;
pub const SE_ECL_PENUMBBEG_VISIBLE: u32 = 8192;
pub const SE_ECL_PENUMBEND_VISIBLE: u32 = 16384;
pub const SE_ECL_OCC_BEG_DAYLIGHT: u32 = 8192;
pub const SE_ECL_OCC_END_DAYLIGHT: u32 = 16384;
pub const SE_ECL_ONE_TRY: u32 = 32768;

pub const SE_CALC_RISE: u32 = 1;
pub const SE_CALC_SET: u32 = 2;
pub const SE_CALC_MTRANSIT: u32 = 4;
pub const SE_CALC_ITRANSIT: u32 = 8;
pub const SE_BIT_GEOHOR: u32 = 128;
pub const SE_BIT_DISC_CENTER: u32 = 256;
pub const SE_BIT_NO_REFRACTION: u32 = 512;
pub const SE_BIT_CIVIL_TWILIGHT: u32 = 1024;
pub const SE_BIT_NAUTIC_TWILIGHT: u32 = 2048;
pub const SE_BIT_ASTRO_TWILIGHT: u32 = 4096;
pub const SE_BIT_DISC_BOTTOM: u32 = 8192;
pub const SE_BIT_FIXED_DISC_SIZE: u32 = 16384;
pub const SE_BIT_HINDU_RISING: u32 = SE_BIT_GEOHOR | SE_BIT_DISC_CENTER | SE_BIT_NO_REFRACTION;

// ---------------------------------------------------------------------------
// Public Re-exports of Pure-Rust `swe_*` / `swi_*` Functions
// ---------------------------------------------------------------------------

pub use crate::astrometry::{
    swe_calc, swe_calc_ecl_eq_ut, swe_calc_ut, swe_calcvec_ut, swe_deltat_ex, swe_fixstar2_ut,
    swe_close, swe_get_astro_models, swe_get_ayanamsa_ex_ut, swe_get_ayanamsa_name,
    swe_get_denum, swe_get_planet_name, swe_get_tid_acc, swe_julday, swe_lun_eclipse_when,
    swe_nod_aps_ut, swe_pheno_ut, swe_revjul, swe_set_astro_models, swe_set_delta_t_userdef,
    swe_set_ephe_path, swe_set_interpolate_nut, swe_set_jpl_file, swe_set_sid_mode,
    swe_set_sid_mode_if_changed, swe_set_tid_acc, swe_set_topo, swe_sidtime,
    swe_sol_eclipse_when_glob, swe_split_deg, swe_version,
};
pub use crate::blob::{
    swi_ast300_count, swi_ast300_entry_meta, swi_ast300_eval_helio, swi_ast300_get_name,
    swi_ast300_has_body, swi_get_ephe_blob_info, swi_mount_external_ephe_blob,
};
pub use crate::cache::{swe_cache_clear, swe_cache_get_stats};
pub use crate::time::{
    swe_jdet_to_utc, swe_jdut1_to_utc, swe_utc_time_zone, swe_utc_to_jd,
};
pub use crate::houses::{
    swe_azalt, swe_azalt_rev, swe_houses, swe_houses_armc, swe_houses_armc_ex2, swe_houses_ex,
    swe_houses_ex2, swe_refrac, swe_refrac_extended, swe_rise_trans, swe_rise_trans_true_hor,
};
pub use crate::simd_cheb::{swi_echeb, swi_echeb3_simd, swi_edcheb};
