//! One registry for every chart point.
//!
//! Planets, nodes, asteroids, angles, lots and midpoints are all "points"
//! with an `i32` ID, so any feature that takes a list of IDs (wheel,
//! aspects, alerts, widgets, ACG, scripts) takes all of them alike.
//!
//! - `id >= 0`: an ephemeris body (Swiss Ephemeris numbering, asteroids at
//!   `SE_AST_OFFSET + n`).
//! - Virtual points derive from others: the South Node, the angles, the
//!   Lots of Fortune and Spirit, and the midpoint of any two points.
//!
//! A consumer asks [`ephemeris_inputs`] what to compute, computes those,
//! then calls [`derive`] for each requested ID.

use crate::bodies::SOUTH_NODE_ID;
use crate::midpoints::{midpoint_pair, near_midpoint_lon};

pub const ASC_ID: i32 = -201;
pub const MC_ID: i32 = -202;
pub const DSC_ID: i32 = -203;
pub const IC_ID: i32 = -204;
pub const VERTEX_ID: i32 = -205;
pub const ANTI_VERTEX_ID: i32 = -206;
pub const EAST_POINT_ID: i32 = -207;
pub const FORTUNE_ID: i32 = -301;
pub const SPIRIT_ID: i32 = -302;

const SUN: i32 = 0;
const MOON: i32 = 1;
const TRUE_NODE: i32 = 11;

/// Glyphs of the virtual points other than midpoints (names live in
/// `bodies::KNOWN_BODIES`).
pub const VIRTUAL_GLYPHS: &[(i32, &str)] = &[
    (SOUTH_NODE_ID, "☋"),
    (ASC_ID, "AC"),
    (MC_ID, "MC"),
    (DSC_ID, "DC"),
    (IC_ID, "IC"),
    (VERTEX_ID, "Vx"),
    (ANTI_VERTEX_ID, "AVx"),
    (EAST_POINT_ID, "EP"),
    (FORTUNE_ID, "⊗"),
    (SPIRIT_ID, "⊙"),
];

/// How a point is obtained.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Source {
    Ephemeris(i32),
    /// The point opposite another (the South Node opposite the True Node).
    Opposite(i32),
    /// A chart angle; needs [`ChartFrame`].
    Angle(i32),
    /// Fortune or Spirit; needs [`ChartFrame`] plus Sun and Moon.
    Lot(i32),
    Midpoint(i32, i32),
}

pub fn source(id: i32) -> Source {
    if id >= 0 {
        return Source::Ephemeris(id);
    }
    if let Some((a, b)) = midpoint_pair(id) {
        return Source::Midpoint(a, b);
    }
    match id {
        SOUTH_NODE_ID => Source::Opposite(TRUE_NODE),
        EAST_POINT_ID..=ASC_ID => Source::Angle(id),
        FORTUNE_ID | SPIRIT_ID => Source::Lot(id),
        // Unknown negative IDs pass through and simply fail to resolve.
        _ => Source::Ephemeris(id),
    }
}

/// True for IDs with a known derivation or any ephemeris ID.
pub fn is_virtual(id: i32) -> bool {
    !matches!(source(id), Source::Ephemeris(_))
}

/// Glyph of a virtual point (midpoints excluded).
pub fn virtual_glyph(id: i32) -> Option<&'static str> {
    VIRTUAL_GLYPHS.iter().find(|p| p.0 == id).map(|p| p.1)
}

/// Whether a point depends on the chart's place and houses.
pub fn needs_chart_frame(id: i32) -> bool {
    match source(id) {
        Source::Angle(_) | Source::Lot(_) => true,
        Source::Midpoint(a, b) => needs_chart_frame(a) || needs_chart_frame(b),
        _ => false,
    }
}

/// The ephemeris bodies needed to produce `ids`, in first-seen order.
pub fn ephemeris_inputs(ids: &[i32]) -> Vec<i32> {
    fn walk(id: i32, out: &mut Vec<i32>) {
        match source(id) {
            Source::Ephemeris(e) => {
                if !out.contains(&e) {
                    out.push(e);
                }
            }
            Source::Opposite(base) => walk(base, out),
            Source::Angle(_) => {}
            Source::Lot(_) => {
                walk(SUN, out);
                walk(MOON, out);
            }
            Source::Midpoint(a, b) => {
                walk(a, out);
                walk(b, out);
            }
        }
    }
    let mut out = Vec::with_capacity(ids.len() + 2);
    for &id in ids {
        walk(id, &mut out);
    }
    out
}

/// A point's position. `eq` is (RA, Dec, Dec speed) in degrees when known.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PointState {
    pub lon: f64,
    pub lat: f64,
    pub dist: f64,
    pub speed: f64,
    pub eq: Option<(f64, f64, f64)>,
}

/// What angles and lots are derived from, in the chart's zodiac.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ChartFrame {
    pub asc: f64,
    pub mc: f64,
    pub vertex: f64,
    pub east_point: f64,
    /// True obliquity of the date, for RA/Dec of derived ecliptic points.
    pub eps_deg: f64,
}

/// Derives a point from ephemeris states (`get`) and, for angles and lots,
/// the chart frame. None when an input is missing.
pub fn derive(
    id: i32,
    get: &dyn Fn(i32) -> Option<PointState>,
    frame: Option<&ChartFrame>,
    eps_deg: f64,
) -> Option<PointState> {
    let zodiac_point = |lon: f64| {
        let lon = lon.rem_euclid(360.0);
        let (ra, dec) = crate::midpoints::ecliptic_to_equatorial(lon, 0.0, eps_deg);
        PointState { lon, lat: 0.0, dist: 0.0, speed: 0.0, eq: Some((ra, dec, 0.0)) }
    };
    match source(id) {
        Source::Ephemeris(e) => get(e),
        Source::Opposite(base) => {
            let b = derive(base, get, frame, eps_deg)?;
            Some(PointState {
                lon: (b.lon + 180.0).rem_euclid(360.0),
                lat: -b.lat,
                dist: b.dist,
                speed: b.speed,
                eq: b.eq.map(|(r, d, sd)| ((r + 180.0).rem_euclid(360.0), -d, -sd)),
            })
        }
        Source::Angle(a) => {
            let f = frame?;
            Some(zodiac_point(match a {
                ASC_ID => f.asc,
                MC_ID => f.mc,
                DSC_ID => f.asc + 180.0,
                IC_ID => f.mc + 180.0,
                VERTEX_ID => f.vertex,
                ANTI_VERTEX_ID => f.vertex + 180.0,
                _ => f.east_point,
            }))
        }
        Source::Lot(l) => {
            let f = frame?;
            let (sun, moon) = (get(SUN)?.lon, get(MOON)?.lon);
            // Day chart: the Sun above the horizon, i.e. in houses 7-12.
            let day = (sun - f.asc).rem_euclid(360.0) > 180.0;
            let fortune_like = (l == FORTUNE_ID) == day;
            Some(zodiac_point(if fortune_like {
                f.asc + moon - sun
            } else {
                f.asc + sun - moon
            }))
        }
        Source::Midpoint(a, b) => {
            let (pa, pb) = (derive(a, get, frame, eps_deg)?, derive(b, get, frame, eps_deg)?);
            let lon = near_midpoint_lon(pa.lon, pb.lon);
            let (ra, dec) = match (pa.eq, pb.eq) {
                (Some(ea), Some(eb)) => crate::midpoints::midpoint_equatorial(ea.0, ea.1, eb.0, eb.1, eps_deg),
                _ => crate::midpoints::ecliptic_to_equatorial(lon, 0.0, eps_deg),
            };
            let sdec = match (pa.eq, pb.eq) {
                (Some(ea), Some(eb)) => (ea.2 + eb.2) / 2.0,
                _ => 0.0,
            };
            Some(PointState {
                lon,
                lat: 0.0,
                dist: (pa.dist + pb.dist) / 2.0,
                speed: (pa.speed + pb.speed) / 2.0,
                eq: Some((ra, dec, sdec)),
            })
        }
    }
}

/// Coarse family, for grouping pickers.
pub fn category(id: i32) -> &'static str {
    match source(id) {
        Source::Midpoint(..) => "midpoint",
        Source::Angle(_) => "angle",
        Source::Lot(_) => "lot",
        Source::Opposite(_) => "node",
        Source::Ephemeris(e) => match e {
            0..=9 | 14 => "planet",
            10 | 11 => "node",
            12 | 13 | 21 | 22 => "point",
            15..=20 => "asteroid",
            40..=48 => "uranian",
            e if e >= 10_000 => "asteroid",
            _ => "point",
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn eph(id: i32) -> Option<PointState> {
        let lon = match id {
            0 => 100.0,
            1 => 40.0,
            11 => 10.0,
            _ => return None,
        };
        Some(PointState { lon, lat: 1.0, dist: 1.0, speed: 1.0, eq: None })
    }

    const FRAME: ChartFrame = ChartFrame { asc: 200.0, mc: 110.0, vertex: 300.0, east_point: 205.0, eps_deg: 23.44 };

    #[test]
    fn derives_every_kind() {
        let d = |id| derive(id, &eph, Some(&FRAME), 23.44).map(|p| p.lon);
        assert_eq!(d(0), Some(100.0));
        assert_eq!(d(SOUTH_NODE_ID), Some(190.0));
        assert_eq!(d(DSC_ID), Some(20.0));
        assert_eq!(d(IC_ID), Some(290.0));
        assert_eq!(d(ANTI_VERTEX_ID), Some(120.0));
        // Sun at 100 with ASC 200 is in the 9th house: a day chart.
        assert_eq!(d(FORTUNE_ID), Some(140.0)); // ASC + Moon - Sun
        assert_eq!(d(SPIRIT_ID), Some(260.0)); // ASC + Sun - Moon
        let sun_asc = crate::midpoints::midpoint_id(0, ASC_ID).unwrap();
        assert_eq!(d(sun_asc), Some(150.0));
        // Angles need the chart frame.
        assert_eq!(derive(ASC_ID, &eph, None, 23.44), None);
    }

    #[test]
    fn inputs_cover_dependencies() {
        let sun_asc = crate::midpoints::midpoint_id(0, ASC_ID).unwrap();
        assert_eq!(ephemeris_inputs(&[SOUTH_NODE_ID, FORTUNE_ID, sun_asc, MC_ID]), vec![11, 0, 1]);
        assert!(needs_chart_frame(sun_asc));
        assert_eq!(category(sun_asc), "midpoint");
        assert_eq!(category(ASC_ID), "angle");
    }
}
