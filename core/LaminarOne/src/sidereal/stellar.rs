//! Fixed-star reference subsystem for stellar-anchored ayanamshas and star drift studies.
//!
//! Propagates ICRS J2000.0 6-parameter catalog astrometry `(RA, Dec, pm_ra*cos(dec), pm_dec,
//! parallax, radial velocity)` in full 3D space motion (including secular foreshortening and
//! parallax) before rotating into any target celestial reference frame.
//!
//! Crucially, this subsystem keeps explicit separation between:
//! - A star's **physical celestial coordinates** at `date` (`compute_star_position`), and
//! - An **astrological convention** that pins that star to a designated sidereal longitude
//!   (`compute_star_locked_ayanamsha`).

use serde::{Deserialize, Serialize};
use std::ffi::CString;
use std::os::raw::c_char;

use crate::bindings::{swe_fixstar2_ut, SEFLG_MOSEPH, SEFLG_NONUT, SEFLG_SWIEPH, SEFLG_TRUEPOS};
use crate::sidereal::frames::RotationMatrix3;
use crate::sidereal::models::{
    normalize_rad, CartesianPosition, JulianDate, SiderealError, SphericalPosition,
    ARCSEC_TO_RAD, DAYS_PER_JULIAN_YEAR, DEG_TO_RAD, PARSEC_TO_AU,
};
use crate::sidereal::nutation::NutationModel;
use crate::sidereal::precession::PrecessionModel;
use crate::sidereal::reference::{ScopedSweStateGuard, SweModelTuple};

/// ICRS J2000.0 6-parameter astrometric entry matching Hipparcos / `sefstars.txt` conventions.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StellarCatalogEntry {
    pub key: String,
    pub common_name: String,
    pub bayer_designation: String,
    /// legacy ephemeris star identifier (e.g. `",alVir"` for Spica) if present in `sefstars.txt`.
    pub swe_lookup_key: Option<String>,
    /// ICRS Right Ascension at J2000.0 (radians).
    pub ra_j2000_rad: f64,
    /// ICRS Declination at J2000.0 (radians).
    pub dec_j2000_rad: f64,
    /// Proper motion in RA multiplied by `cos(dec0)`, in `mas/yr` (`0.001"/yr`).
    pub pm_ra_cosdec_mas_yr: f64,
    /// Proper motion in Declination, in `mas/yr` (`0.001"/yr`).
    pub pm_dec_mas_yr: f64,
    /// Annual parallax in `mas` (`0.001"`). Use `<= 0.0` for extragalactic / distant fixed markers.
    pub parallax_mas: f64,
    /// Heliocentric/barycentric radial velocity in `km/s`.
    pub radial_velocity_km_s: f64,
    /// Reference epoch of astrometry (default J2000.0).
    pub epoch: JulianDate,
    pub source: String,
}

/// Curated reference stars used in sidereal astrology and galactic coordinate anchors.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", content = "custom", rename_all = "camelCase")]
pub enum StellarAnchor {
    /// Spica / Chitra (`α Vir`), traditionally anchored at 0° Libra (`180°` = `π rad`).
    Spica,
    /// Revati (`ζ Psc A`), traditionally anchored near `359°50'` (`29°50'` Pisces).
    RevatiZetaPsc,
    /// Pushya / Asellus Australis (`δ Cnc`), anchored at `106°` (16° Cancer).
    PushyaDeltaCnc,
    /// Mula / Shaula (`λ Sco`), anchored at `240°` (0° Sagittarius).
    MulaLambdaSco,
    /// Aldebaran / Rohini (`α Tau`), anchored at `45°` (15° Taurus).
    Aldebaran,
    /// Regulus / Magha (`α Leo`), historically linked to 0° Leo / 29°50' Leo.
    Regulus,
    /// Antares / Jyeshtha (`α Sco`).
    Antares,
    /// Galactic Center (`Sgr A*`), ICRSVLBI radio position.
    GalacticCenterSgrA,
    /// North Galactic Pole (IAU 1958, B1950 `12h49m, +27°24'` precessed to ICRS).
    GalacticPoleIau1958,
    /// North Galactic Pole (Modern Liu/Zhu/Zhang 2010 / Hipparcos).
    GalacticPoleModern,
    /// User-supplied ICRS J2000 catalog entry.
    Custom(StellarCatalogEntry),
}

#[inline]
const fn hms_to_rad(h: f64, m: f64, s: f64) -> f64 {
    (h + m / 60.0 + s / 3600.0) * 15.0 * DEG_TO_RAD
}

#[inline]
const fn dms_to_rad(sign: f64, d: f64, m: f64, s: f64) -> f64 {
    sign * (d + m / 60.0 + s / 3600.0) * DEG_TO_RAD
}

impl StellarAnchor {
    /// Returns the curated ICRS J2000.0 astrometric record (aligned with `ephe/sefstars.txt`).
    pub fn catalog_entry(&self) -> StellarCatalogEntry {
        match self {
            Self::Spica => StellarCatalogEntry {
                key: "spica".to_string(),
                common_name: "Spica (Chitra)".to_string(),
                bayer_designation: "α Vir".to_string(),
                swe_lookup_key: Some("Spica".to_string()),
                ra_j2000_rad: hms_to_rad(13.0, 25.0, 11.57937),
                dec_j2000_rad: dms_to_rad(-1.0, 11.0, 9.0, 40.7501),
                pm_ra_cosdec_mas_yr: -42.35,
                pm_dec_mas_yr: -30.67,
                parallax_mas: 13.06,
                radial_velocity_km_s: 1.0,
                epoch: JulianDate::j2000(),
                source: "Hipparcos / sefstars.txt (ICRS J2000.0)".to_string(),
            },
            Self::RevatiZetaPsc => StellarCatalogEntry {
                key: "revati".to_string(),
                common_name: "Revati (ζ Psc)".to_string(),
                bayer_designation: "ζ Psc A".to_string(),
                swe_lookup_key: Some(",zePsc".to_string()),
                ra_j2000_rad: hms_to_rad(1.0, 13.0, 43.88735),
                dec_j2000_rad: dms_to_rad(1.0, 7.0, 34.0, 31.2745),
                pm_ra_cosdec_mas_yr: 145.0,
                pm_dec_mas_yr: -55.69,
                parallax_mas: 18.76,
                radial_velocity_km_s: 15.0,
                epoch: JulianDate::j2000(),
                source: "Hipparcos / sefstars.txt (ICRS J2000.0)".to_string(),
            },
            Self::PushyaDeltaCnc => StellarCatalogEntry {
                key: "pushya".to_string(),
                common_name: "Pushya (Asellus Australis)".to_string(),
                bayer_designation: "δ Cnc".to_string(),
                swe_lookup_key: Some(",deCnc".to_string()),
                ra_j2000_rad: hms_to_rad(8.0, 44.0, 41.09921),
                dec_j2000_rad: dms_to_rad(1.0, 18.0, 9.0, 15.5034),
                pm_ra_cosdec_mas_yr: -17.67,
                pm_dec_mas_yr: -229.26,
                parallax_mas: 24.98,
                radial_velocity_km_s: 17.14,
                epoch: JulianDate::j2000(),
                source: "Hipparcos / sefstars.txt (ICRS J2000.0)".to_string(),
            },
            Self::MulaLambdaSco => StellarCatalogEntry {
                key: "mula".to_string(),
                common_name: "Mula / Shaula (λ Sco)".to_string(),
                bayer_designation: "λ Sco".to_string(),
                swe_lookup_key: Some(",laSco".to_string()),
                ra_j2000_rad: hms_to_rad(17.0, 33.0, 36.52012),
                dec_j2000_rad: dms_to_rad(-1.0, 37.0, 6.0, 13.7648),
                pm_ra_cosdec_mas_yr: -8.53,
                pm_dec_mas_yr: -30.8,
                parallax_mas: 5.71,
                radial_velocity_km_s: -3.0,
                epoch: JulianDate::j2000(),
                source: "Hipparcos / sefstars.txt (ICRS J2000.0)".to_string(),
            },
            Self::Aldebaran => StellarCatalogEntry {
                key: "aldebaran".to_string(),
                common_name: "Aldebaran (Rohini)".to_string(),
                bayer_designation: "α Tau".to_string(),
                swe_lookup_key: Some("Aldebaran".to_string()),
                ra_j2000_rad: hms_to_rad(4.0, 35.0, 55.23907),
                dec_j2000_rad: dms_to_rad(1.0, 16.0, 30.0, 33.4885),
                pm_ra_cosdec_mas_yr: 63.45,
                pm_dec_mas_yr: -188.94,
                parallax_mas: 48.94,
                radial_velocity_km_s: 54.26,
                epoch: JulianDate::j2000(),
                source: "Hipparcos / sefstars.txt (ICRS J2000.0)".to_string(),
            },
            Self::Regulus => StellarCatalogEntry {
                key: "regulus".to_string(),
                common_name: "Regulus (Magha)".to_string(),
                bayer_designation: "α Leo".to_string(),
                swe_lookup_key: Some("Regulus".to_string()),
                ra_j2000_rad: hms_to_rad(10.0, 8.0, 22.311),
                dec_j2000_rad: dms_to_rad(1.0, 11.0, 58.0, 1.95),
                pm_ra_cosdec_mas_yr: -248.73,
                pm_dec_mas_yr: 5.59,
                parallax_mas: 41.13,
                radial_velocity_km_s: 5.9,
                epoch: JulianDate::j2000(),
                source: "Hipparcos (ICRS J2000.0)".to_string(),
            },
            Self::Antares => StellarCatalogEntry {
                key: "antares".to_string(),
                common_name: "Antares (Jyeshtha)".to_string(),
                bayer_designation: "α Sco".to_string(),
                swe_lookup_key: Some("Antares".to_string()),
                ra_j2000_rad: hms_to_rad(16.0, 29.0, 24.4597),
                dec_j2000_rad: dms_to_rad(-1.0, 26.0, 25.0, 55.209),
                pm_ra_cosdec_mas_yr: -12.11,
                pm_dec_mas_yr: -23.3,
                parallax_mas: 5.89,
                radial_velocity_km_s: -3.4,
                epoch: JulianDate::j2000(),
                source: "Hipparcos (ICRS J2000.0)".to_string(),
            },
            Self::GalacticCenterSgrA => StellarCatalogEntry {
                key: "sgr_a".to_string(),
                common_name: "Galactic Center (Sgr A*)".to_string(),
                bayer_designation: "Sgr A*".to_string(),
                swe_lookup_key: Some(",SgrA*".to_string()),
                ra_j2000_rad: hms_to_rad(17.0, 45.0, 40.03599),
                dec_j2000_rad: dms_to_rad(-1.0, 29.0, 0.0, 28.1699),
                pm_ra_cosdec_mas_yr: -2.755718425,
                pm_dec_mas_yr: -5.547,
                parallax_mas: 0.125,
                radial_velocity_km_s: 0.0,
                epoch: JulianDate::j2000(),
                source: "Reid & Brunthaler / sefstars.txt (ICRS J2000.0)".to_string(),
            },
            Self::GalacticPoleIau1958 => StellarCatalogEntry {
                key: "gp_1958".to_string(),
                common_name: "North Galactic Pole (IAU 1958)".to_string(),
                bayer_designation: "GP1958".to_string(),
                swe_lookup_key: Some(",GP1958".to_string()),
                ra_j2000_rad: hms_to_rad(12.0, 51.0, 26.27469),
                dec_j2000_rad: dms_to_rad(1.0, 27.0, 7.0, 41.7087),
                pm_ra_cosdec_mas_yr: 0.0,
                pm_dec_mas_yr: 0.0,
                parallax_mas: 0.0,
                radial_velocity_km_s: 0.0,
                epoch: JulianDate::j2000(),
                source: "IAU 1958 Galactic System / sefstars.txt".to_string(),
            },
            Self::GalacticPoleModern => StellarCatalogEntry {
                key: "gp_modern".to_string(),
                common_name: "North Galactic Pole (Modern Liu et al. 2010)".to_string(),
                bayer_designation: "GPol".to_string(),
                swe_lookup_key: Some(",GPol".to_string()),
                ra_j2000_rad: hms_to_rad(12.0, 51.0, 36.7151981),
                dec_j2000_rad: dms_to_rad(1.0, 27.0, 6.0, 11.193172),
                pm_ra_cosdec_mas_yr: 0.0,
                pm_dec_mas_yr: 0.0,
                parallax_mas: 0.0,
                radial_velocity_km_s: 0.0,
                epoch: JulianDate::j2000(),
                source: "Liu, Zhu & Zhang A&A (2010) / sefstars.txt".to_string(),
            },
            Self::Custom(entry) => entry.clone(),
        }
    }

    /// Propagates the star's 3D ICRS position vector from its catalog epoch to `date_tt`
    /// including linear space velocity `(pm_ra, pm_dec, radial_velocity)` and secular perspective
    /// acceleration (rigorous barycentric Cartesian propagation `r(t) = r_0 + v_0 * dt`).
    pub fn icrs_unit_vector_at(&self, date_tt: JulianDate) -> Result<CartesianPosition, SiderealError> {
        let e = self.catalog_entry();
        if !e.ra_j2000_rad.is_finite() || !e.dec_j2000_rad.is_finite() {
            return Err(SiderealError::InvalidCoordinates(format!(
                "Invalid RA/Dec in star entry '{}'",
                e.common_name
            )));
        }
        let dt_years = date_tt.diff_days(e.epoch) / DAYS_PER_JULIAN_YEAR;

        let (sa, ca) = e.ra_j2000_rad.sin_cos();
        let (sd, cd) = e.dec_j2000_rad.sin_cos();

        // Radial unit vector p0, tangent East p_alpha, tangent North p_delta in ICRS:
        let p0 = CartesianPosition {
            x: cd * ca,
            y: cd * sa,
            z: sd,
        };
        let p_alpha = CartesianPosition {
            x: -sa,
            y: ca,
            z: 0.0,
        };
        let p_delta = CartesianPosition {
            x: -sd * ca,
            y: -sd * sa,
            z: cd,
        };

        // Angular proper motion components in radians / Julian year:
        let mas_to_rad = 1e-3 * ARCSEC_TO_RAD;
        let mu_alpha = e.pm_ra_cosdec_mas_yr * mas_to_rad; // already includes cos(dec0)
        let mu_delta = e.pm_dec_mas_yr * mas_to_rad;

        // Perspective/foreshortening term when parallax & radial velocity are meaningful:
        // km/s -> AU/yr = km_s * (86400 * 365.25) / 1.495978707e8 = 0.2109450211...
        // Divided by distance_AU (= 1000 * PARSEC_TO_AU / parallax_mas) gives rad/yr:
        const KM_S_TO_AU_YR: f64 = (86400.0 * DAYS_PER_JULIAN_YEAR) / 149_597_870.7;
        let mu_radial = if e.parallax_mas > 1e-6 && e.radial_velocity_km_s.abs() > 1e-6 {
            let dist_au = (1000.0 / e.parallax_mas) * PARSEC_TO_AU;
            (e.radial_velocity_km_s * KM_S_TO_AU_YR) / dist_au
        } else {
            0.0
        };

        // Vector differential equation integration to normalized line-of-sight vector:
        let propagated = CartesianPosition {
            x: p0.x * (1.0 + mu_radial * dt_years) + (mu_alpha * p_alpha.x + mu_delta * p_delta.x) * dt_years,
            y: p0.y * (1.0 + mu_radial * dt_years) + (mu_alpha * p_alpha.y + mu_delta * p_delta.y) * dt_years,
            z: p0.z * (1.0 + mu_radial * dt_years) + (mu_alpha * p_alpha.z + mu_delta * p_delta.z) * dt_years,
        };
        propagated.normalized()
    }

    /// Computes physical star coordinates `(lon_rad, lat_rad, 1.0)` on the ecliptic under the
    /// requested precession & nutation models using pure-Rust 3D rotation matrices.
    pub fn ecliptic_position_at(
        &self,
        date_tt: JulianDate,
        precession: &PrecessionModel,
        nutation: NutationModel,
    ) -> Result<SphericalPosition, SiderealError> {
        let v_icrs = self.icrs_unit_vector_at(date_tt)?;
        let bias = PrecessionModel::frame_bias_gcrs_to_j2000(
            precession.metadata().default_frame_bias,
        );
        let p = precession.matrix_j2000_to_date_equatorial(date_tt);
        let mean_eps = precession.mean_obliquity_rad(date_tt);
        let true_eps = if nutation == NutationModel::None {
            mean_eps
        } else {
            mean_eps + nutation.evaluate(date_tt, precession).delta_eps_rad
        };
        let n = nutation.matrix_mean_to_true_equatorial(date_tt, mean_eps, precession);
        let mat = RotationMatrix3::rot_x(true_eps).mul_mat(&n.mul_mat(&p.mul_mat(&bias)));
        let rotated = mat.mul_vec(v_icrs);
        crate::sidereal::transforms::cartesian_to_spherical(rotated)
    }

    /// Computes a **star-locked ayanamsha** in radians: the tropical ecliptic longitude of this
    /// physical star minus the designated conventional sidereal longitude `target_sidereal_lon_rad`.
    ///
    /// For example, `Spica` anchored at `π rad` (`0° Libra = 180°`) yields True Chitrapaksha ayanamsha.
    pub fn star_locked_ayanamsha_rad(
        &self,
        target_sidereal_lon_rad: f64,
        date_tt: JulianDate,
        precession: &PrecessionModel,
        nutation: NutationModel,
    ) -> Result<f64, SiderealError> {
        let star_pos = self.ecliptic_position_at(date_tt, precession, nutation)?;
        Ok(normalize_rad(star_pos.longitude - target_sidereal_lon_rad))
    }

    /// Cross-checks this star's true (geometric, aberration/deflection-free) ecliptic position
    /// via legacy ephemeris `swe_fixstar2_ut` when `sefstars.txt` is available in `ephe_blob.bin`.
    pub fn swe_reference_ecliptic_position(
        &self,
        jd_ut: JulianDate,
        precession: &PrecessionModel,
        nutation: NutationModel,
    ) -> Result<SphericalPosition, SiderealError> {
        let entry = self.catalog_entry();
        let lookup = entry.swe_lookup_key.ok_or_else(|| {
            SiderealError::MissingStellarReference(format!(
                "No legacy star lookup key configured for '{}'",
                entry.common_name
            ))
        })?;
        let mut star_buf = [0 as c_char; 256];
        let c_name = CString::new(lookup.as_str()).map_err(|_| {
            SiderealError::MissingStellarReference("Invalid NUL in star name".to_string())
        })?;
        let bytes = c_name.as_bytes_with_nul();
        for (i, &b) in bytes.iter().enumerate().take(255) {
            star_buf[i] = b as c_char;
        }
        let mut xx = [0.0f64; 6];
        let mut serr = [0 as c_char; 256];
        let mut iflag = (SEFLG_SWIEPH | SEFLG_TRUEPOS) as i32;
        if nutation == NutationModel::None {
            iflag |= SEFLG_NONUT as i32;
        }
        let _guard = ScopedSweStateGuard::with_models(SweModelTuple {
            prec_long: precession.swe_code().unwrap_or(9),
            prec_short: precession.swe_code().unwrap_or(9),
            nut: nutation.swe_code().unwrap_or(4),
            bias: precession.metadata().default_frame_bias.swe_code(),
        });
        let mut rc = unsafe {
            swe_fixstar2_ut(
                star_buf.as_mut_ptr(),
                jd_ut.to_f64(),
                iflag,
                xx.as_mut_ptr(),
                serr.as_mut_ptr(),
            )
        };
        if rc < 0 {
            let mosh_flag = (iflag & !(SEFLG_SWIEPH as i32)) | (SEFLG_MOSEPH as i32);
            rc = unsafe {
                swe_fixstar2_ut(
                    star_buf.as_mut_ptr(),
                    jd_ut.to_f64(),
                    mosh_flag,
                    xx.as_mut_ptr(),
                    serr.as_mut_ptr(),
                )
            };
        }
        if rc < 0 {
            let msg = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }
                .to_string_lossy()
                .into_owned();
            return Err(SiderealError::MissingStellarReference(msg));
        }
        SphericalPosition::from_degrees(xx[0], xx[1], 1.0)
    }
}

/// Returns built-in reference star catalog entries.
pub fn builtin_stellar_catalog() -> Vec<StellarCatalogEntry> {
    vec![
        StellarAnchor::Spica.catalog_entry(),
        StellarAnchor::RevatiZetaPsc.catalog_entry(),
        StellarAnchor::PushyaDeltaCnc.catalog_entry(),
        StellarAnchor::MulaLambdaSco.catalog_entry(),
        StellarAnchor::Aldebaran.catalog_entry(),
        StellarAnchor::Regulus.catalog_entry(),
        StellarAnchor::Antares.catalog_entry(),
        StellarAnchor::GalacticCenterSgrA.catalog_entry(),
        StellarAnchor::GalacticPoleIau1958.catalog_entry(),
        StellarAnchor::GalacticPoleModern.catalog_entry(),
    ]
}
