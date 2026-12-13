//! Coordinate transformations between spherical and Cartesian representations with exact
//! analytical velocity derivatives, plus matrix-pipeline helpers.

use crate::sidereal::frames::RotationMatrix3;
use crate::sidereal::models::{
    normalize_rad, CartesianPosition, CartesianState, SiderealError, SphericalPosition,
    SphericalState,
};

/// Converts spherical coordinates `(lon_rad, lat_rad, r)` to rectangular Cartesian `(x, y, z)`.
#[inline]
pub fn spherical_to_cartesian(s: SphericalPosition) -> CartesianPosition {
    let (slon, clon) = s.longitude.sin_cos();
    let (slat, clat) = s.latitude.sin_cos();
    let r_cos_lat = s.distance * clat;
    CartesianPosition {
        x: r_cos_lat * clon,
        y: r_cos_lat * slon,
        z: s.distance * slat,
    }
}

/// Converts rectangular Cartesian `(x, y, z)` to spherical `(lon_rad, lat_rad, r)`.
pub fn cartesian_to_spherical(c: CartesianPosition) -> Result<SphericalPosition, SiderealError> {
    if !c.x.is_finite() || !c.y.is_finite() || !c.z.is_finite() {
        return Err(SiderealError::InvalidCoordinates(
            "Cartesian coordinates contain non-finite values".to_string(),
        ));
    }
    let rho_sq = c.x * c.x + c.y * c.y;
    let r = (rho_sq + c.z * c.z).sqrt();
    if r == 0.0 {
        return Err(SiderealError::InvalidCoordinates(
            "Zero-length vector cannot be converted to spherical coordinates".to_string(),
        ));
    }
    let rho = rho_sq.sqrt();
    let lon = if rho > 1e-18 {
        normalize_rad(c.y.atan2(c.x))
    } else {
        0.0
    };
    let lat = c.z.atan2(rho);
    Ok(SphericalPosition {
        longitude: lon,
        latitude: lat,
        distance: r,
    })
}

/// Converts a 6D spherical state `(lon, lat, r, dlon, dlat, dr)` into Cartesian `(pos, vel)`
/// using the exact analytical chain rule (`swi_polcart_sp` equivalent).
pub fn spherical_state_to_cartesian(s: SphericalState) -> CartesianState {
    let (slon, clon) = s.position.longitude.sin_cos();
    let (slat, clat) = s.position.latitude.sin_cos();
    let r = s.position.distance;
    let r_clat = r * clat;
    let x = r_clat * clon;
    let y = r_clat * slon;
    let z = r * slat;

    // d/dt (r * cos(lat) * cos(lon)), etc.
    let rho_dot = s.dist_speed * clat - r * slat * s.lat_speed;
    let vx = rho_dot * clon - y * s.lon_speed;
    let vy = rho_dot * slon + x * s.lon_speed;
    let vz = s.dist_speed * slat + r_clat * s.lat_speed;

    CartesianState {
        position: CartesianPosition { x, y, z },
        vx,
        vy,
        vz,
    }
}

/// Converts a 6D Cartesian state `(x, y, z, vx, vy, vz)` into spherical `(pos, speeds)`
/// using the exact analytical Jacobian (`swi_cartpol_sp` equivalent).
pub fn cartesian_state_to_spherical(c: CartesianState) -> Result<SphericalState, SiderealError> {
    let pos = cartesian_to_spherical(c.position)?;
    if !c.vx.is_finite() || !c.vy.is_finite() || !c.vz.is_finite() {
        return Err(SiderealError::InvalidCoordinates(
            "Cartesian velocity contains non-finite values".to_string(),
        ));
    }
    let p = c.position;
    let rho_sq = p.x * p.x + p.y * p.y;
    let r_sq = rho_sq + p.z * p.z;
    let r = r_sq.sqrt();
    let rho = rho_sq.sqrt();

    let dist_speed = (p.x * c.vx + p.y * c.vy + p.z * c.vz) / r;
    let (lon_speed, lat_speed) = if rho_sq > 1e-24 {
        let dl = (p.x * c.vy - p.y * c.vx) / rho_sq;
        let db = (rho_sq * c.vz - p.z * (p.x * c.vx + p.y * c.vy)) / (r_sq * rho);
        (dl, db)
    } else {
        (0.0, 0.0)
    };

    Ok(SphericalState {
        position: pos,
        lon_speed,
        lat_speed,
        dist_speed,
    })
}

/// Rotates a spherical position through `mat` and subtracts `zero_point_offset_rad` along the
/// target plane's longitude axis. Zero degree/arcsecond conversions inside.
#[inline]
pub fn transform_spherical_position(
    pos: SphericalPosition,
    mat: &RotationMatrix3,
    zero_point_offset_rad: f64,
) -> Result<SphericalPosition, SiderealError> {
    let cart = spherical_to_cartesian(pos);
    let rot = mat.mul_vec(cart);
    let mut out = cartesian_to_spherical(rot)?;
    if zero_point_offset_rad != 0.0 {
        out.longitude = normalize_rad(out.longitude - zero_point_offset_rad);
    }
    Ok(out)
}

/// Rotates a 6D spherical state through `mat`, preserving 3D velocity and subtracting
/// `(zero_point_offset_rad, zero_point_rate_rad_day)` along longitude.
#[inline]
pub fn transform_spherical_state(
    state: SphericalState,
    mat: &RotationMatrix3,
    zero_point_offset_rad: f64,
    zero_point_rate_rad_day: f64,
) -> Result<SphericalState, SiderealError> {
    let cart = spherical_state_to_cartesian(state);
    let rot = mat.apply_state(cart);
    let mut out = cartesian_state_to_spherical(rot)?;
    if zero_point_offset_rad != 0.0 {
        out.position.longitude = normalize_rad(out.position.longitude - zero_point_offset_rad);
    }
    out.lon_speed -= zero_point_rate_rad_day;
    Ok(out)
}
