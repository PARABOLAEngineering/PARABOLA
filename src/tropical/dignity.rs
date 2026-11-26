//! Tropical Essential Dignities (Egyptian/Lilly/CriticalGreek Bounds, Dorothean/Ptolemaic Triplicities,
//! Faces, Joys, Peregrine), Mutual Reception, Dispositor Graph, Sect/Hayz, Solar Proximity & Bonification.

use laminar_one::geom::{mod_360, shortest_separation_deg, signed_angle_diff_deg};
use serde::{Deserialize, Serialize};

use crate::analysis::FullChartAnalysis;
use crate::zodiac::SIGN_NAMES;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[repr(u8)]
pub enum ClassicalPlanet {
    Sun = 0,
    Moon = 1,
    Mercury = 2,
    Venus = 3,
    Mars = 4,
    Jupiter = 5,
    Saturn = 6,
}

impl ClassicalPlanet {
    pub const ALL: [Self; 7] = [
        Self::Sun, Self::Moon, Self::Mercury, Self::Venus, Self::Mars, Self::Jupiter, Self::Saturn,
    ];
    pub const BOUND_LORDS: [Self; 5] = [
        Self::Jupiter, Self::Venus, Self::Mercury, Self::Mars, Self::Saturn,
    ];

    #[inline]
    pub const fn idx(self) -> usize {
        self as usize
    }

    pub const fn name(self) -> &'static str {
        match self {
            Self::Sun => "Sun",
            Self::Moon => "Moon",
            Self::Mercury => "Mercury",
            Self::Venus => "Venus",
            Self::Mars => "Mars",
            Self::Jupiter => "Jupiter",
            Self::Saturn => "Saturn",
        }
    }

    pub const fn owns_sign(self, s: usize) -> bool {
        let s = s % 12;
        match self {
            Self::Sun => s == 4,
            Self::Moon => s == 3,
            Self::Mercury => s == 2 || s == 5,
            Self::Venus => s == 1 || s == 6,
            Self::Mars => s == 0 || s == 7,
            Self::Jupiter => s == 8 || s == 11,
            Self::Saturn => s == 9 || s == 10,
        }
    }

    pub const fn exalt_sign_and_deg(self) -> (usize, f64) {
        match self {
            Self::Sun => (0, 19.0),
            Self::Moon => (1, 33.0),
            Self::Mercury => (5, 165.0),
            Self::Venus => (11, 357.0),
            Self::Mars => (9, 298.0),
            Self::Jupiter => (3, 105.0),
            Self::Saturn => (6, 201.0),
        }
    }

    pub const fn detriment_sign(self, s: usize) -> bool {
        self.owns_sign((s + 6) % 12)
    }

    pub const fn fall_sign(self) -> usize {
        (self.exalt_sign_and_deg().0 + 6) % 12
    }

    pub const fn joy_house(self) -> u8 {
        match self {
            Self::Mercury => 1,
            Self::Moon => 3,
            Self::Venus => 5,
            Self::Mars => 6,
            Self::Sun => 9,
            Self::Jupiter => 11,
            Self::Saturn => 12,
        }
    }

    pub const fn is_diurnal_sect(self) -> Option<bool> {
        match self {
            Self::Sun | Self::Jupiter | Self::Saturn => Some(true),
            Self::Moon | Self::Venus | Self::Mars => Some(false),
            Self::Mercury => None, // Determined by oriental/occidental
        }
    }

    pub const fn mean_speed_deg_per_day(self) -> f64 {
        match self {
            Self::Sun => 0.9856,
            Self::Moon => 13.1764,
            Self::Mercury | Self::Venus => 0.9856,
            Self::Mars => 0.5240,
            Self::Jupiter => 0.0831,
            Self::Saturn => 0.0335,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BoundsProfile {
    #[default]
    Egyptian,
    LillyPtolemaic,
    CriticalGreekPtolemaic,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TriplicityProfile {
    #[default]
    Dorothean,
    PtolemaicLilly,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TropicalDignityConfig {
    #[serde(default)]
    pub bounds: BoundsProfile,
    #[serde(default)]
    pub triplicity: TriplicityProfile,
}

use ClassicalPlanet::{Jupiter as Ju, Mars as Ma, Mercury as Me, Moon as Mo, Saturn as Sa, Sun as Su, Venus as Ve};

pub const EGYPTIAN_BOUNDS: [[(ClassicalPlanet, u8); 5]; 12] = [
    [(Ju, 6), (Ve, 12), (Me, 20), (Ma, 25), (Sa, 30)], // Ari
    [(Ve, 8), (Me, 14), (Ju, 22), (Sa, 27), (Ma, 30)], // Tau
    [(Me, 6), (Ju, 12), (Ve, 17), (Ma, 24), (Sa, 30)], // Gem
    [(Ma, 7), (Ve, 13), (Me, 19), (Ju, 26), (Sa, 30)], // Can
    [(Ju, 6), (Ve, 11), (Sa, 18), (Me, 24), (Ma, 30)], // Leo
    [(Me, 7), (Ve, 17), (Ju, 21), (Ma, 28), (Sa, 30)], // Vir
    [(Sa, 6), (Me, 14), (Ju, 21), (Ve, 28), (Ma, 30)], // Lib
    [(Ma, 7), (Ve, 11), (Me, 19), (Ju, 24), (Sa, 30)], // Sco
    [(Ju, 12), (Ve, 17), (Me, 21), (Sa, 26), (Ma, 30)], // Sag
    [(Me, 7), (Ju, 14), (Ve, 22), (Sa, 26), (Ma, 30)], // Cap
    [(Me, 7), (Ve, 13), (Ju, 20), (Ma, 25), (Sa, 30)], // Aqu
    [(Ve, 12), (Ju, 16), (Me, 19), (Ma, 28), (Sa, 30)], // Pis
];

pub const LILLY_BOUNDS: [[(ClassicalPlanet, u8); 5]; 12] = [
    [(Ju, 6), (Ve, 14), (Me, 21), (Ma, 26), (Sa, 30)],
    [(Ve, 8), (Me, 15), (Ju, 22), (Sa, 26), (Ma, 30)],
    [(Me, 7), (Ju, 14), (Ve, 21), (Sa, 25), (Ma, 30)],
    [(Ma, 6), (Ju, 13), (Me, 20), (Ve, 27), (Sa, 30)],
    [(Sa, 6), (Me, 13), (Ve, 19), (Ju, 25), (Ma, 30)],
    [(Me, 7), (Ve, 13), (Ju, 18), (Sa, 24), (Ma, 30)],
    [(Sa, 6), (Ve, 11), (Ju, 19), (Me, 24), (Ma, 30)],
    [(Ma, 6), (Ju, 14), (Ve, 21), (Me, 27), (Sa, 30)],
    [(Ju, 8), (Ve, 14), (Me, 19), (Sa, 25), (Ma, 30)],
    [(Ve, 6), (Me, 12), (Ju, 19), (Ma, 25), (Sa, 30)],
    [(Sa, 6), (Me, 12), (Ve, 20), (Ju, 25), (Ma, 30)],
    [(Ve, 8), (Ju, 14), (Me, 20), (Ma, 26), (Sa, 30)],
];

pub const CRITICAL_GREEK_BOUNDS: [[(ClassicalPlanet, u8); 5]; 12] = [
    [(Ju, 6), (Ve, 14), (Me, 21), (Ma, 26), (Sa, 30)],
    [(Ve, 8), (Me, 15), (Ju, 22), (Sa, 24), (Ma, 30)],
    [(Me, 7), (Ju, 13), (Ve, 20), (Ma, 26), (Sa, 30)],
    [(Ma, 6), (Ju, 13), (Me, 20), (Ve, 27), (Sa, 30)],
    [(Ju, 6), (Me, 13), (Sa, 19), (Ve, 25), (Ma, 30)],
    [(Me, 7), (Ve, 13), (Ju, 18), (Sa, 24), (Ma, 30)],
    [(Sa, 6), (Ve, 11), (Me, 16), (Ju, 24), (Ma, 30)],
    [(Ma, 6), (Ve, 13), (Ju, 21), (Me, 27), (Sa, 30)],
    [(Ju, 8), (Ve, 14), (Me, 19), (Sa, 25), (Ma, 30)],
    [(Ve, 6), (Me, 12), (Ju, 19), (Sa, 25), (Ma, 30)],
    [(Sa, 6), (Me, 12), (Ve, 20), (Ju, 25), (Ma, 30)],
    [(Ve, 8), (Ju, 14), (Me, 20), (Ma, 25), (Sa, 30)],
];

#[inline]
pub fn bounds_table(profile: BoundsProfile) -> &'static [[(ClassicalPlanet, u8); 5]; 12] {
    match profile {
        BoundsProfile::Egyptian => &EGYPTIAN_BOUNDS,
        BoundsProfile::LillyPtolemaic => &LILLY_BOUNDS,
        BoundsProfile::CriticalGreekPtolemaic => &CRITICAL_GREEK_BOUNDS,
    }
}

pub fn bounds_ruler(lon_deg: f64, profile: BoundsProfile) -> ClassicalPlanet {
    let norm = mod_360(lon_deg);
    let s = ((norm / 30.0).floor() as usize) % 12;
    let d = norm % 30.0;
    let row = &bounds_table(profile)[s];
    for &(lord, end_deg) in row {
        if d < end_deg as f64 {
            return lord;
        }
    }
    row[4].0
}

pub fn sign_domicile_lord(sign: usize) -> ClassicalPlanet {
    match sign % 12 {
        0 | 7 => Ma,
        1 | 6 => Ve,
        2 | 5 => Me,
        3 => Mo,
        4 => Su,
        8 | 11 => Ju,
        _ => Sa,
    }
}

pub fn sign_exaltation_lord(sign: usize) -> Option<ClassicalPlanet> {
    ClassicalPlanet::ALL
        .into_iter()
        .find(|&p| p.exalt_sign_and_deg().0 == sign % 12)
}

/// Returns `(day, night, participating)` triplicity rulers for `sign % 12`.
/// Ptolemaic/Lilly triplicities have no participating (`None`) ruler, avoiding false
/// participating hits or triple-counting Mars in Water signs.
pub fn triplicity_lords(
    sign: usize,
    profile: TriplicityProfile,
) -> (ClassicalPlanet, ClassicalPlanet, Option<ClassicalPlanet>) {
    match (sign % 4, profile) {
        (0, TriplicityProfile::Dorothean) => (Su, Ju, Some(Sa)), // Fire
        (1, TriplicityProfile::Dorothean) => (Ve, Mo, Some(Ma)), // Earth
        (2, TriplicityProfile::Dorothean) => (Sa, Me, Some(Ju)), // Air
        (3, TriplicityProfile::Dorothean) => (Ve, Ma, Some(Mo)), // Water
        (0, TriplicityProfile::PtolemaicLilly) => (Su, Ju, None),
        (1, TriplicityProfile::PtolemaicLilly) => (Ve, Mo, None),
        (2, TriplicityProfile::PtolemaicLilly) => (Sa, Me, None),
        (3, TriplicityProfile::PtolemaicLilly) => (Ma, Ma, None),
        _ => (Su, Ju, None),
    }
}

/// Chaldean Face (10° Decan) descending order: Ma, Su, Ve, Me, Mo, Sa, Ju starting from 0° Aries.
pub fn face_lord(lon_deg: f64) -> ClassicalPlanet {
    const ORDER: [ClassicalPlanet; 7] = [Ma, Su, Ve, Me, Mo, Sa, Ju];
    let idx = (mod_360(lon_deg) / 10.0).floor() as usize;
    ORDER[idx % 7]
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SectAlignment {
    Hayz,
    HalbhInSect,
    Mixed,
    ContraryToSect,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SolarProximityState {
    ChartSun,
    Cazimi,
    Combust,
    UnderBeams,
    FreeOfSun,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EssentialDignityProfile {
    pub planet: ClassicalPlanet,
    pub lon_deg: f64,
    pub sign: usize,
    pub sign_name: String,
    pub house: u8,
    pub domicile: bool,
    pub exaltation: bool,
    pub triplicity_day: bool,
    pub triplicity_night: bool,
    pub triplicity_participating: bool,
    pub bound: bool,
    pub face: bool,
    pub detriment: bool,
    pub fall: bool,
    pub peregrine: bool,
    pub mitigated_by_mutual_reception: bool,
    pub bound_lord: ClassicalPlanet,
    pub face_lord: ClassicalPlanet,
    pub in_joy: bool,
    pub score: i32,
    pub sect_alignment: SectAlignment,
    pub solar_proximity: SolarProximityState,
    pub in_own_chariot: bool,
    pub oriental: bool,
    pub speed_tier: String,
    pub overcoming_count: usize,
    pub besieged: bool,
    pub adherence_moon: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MutualReception {
    pub a: ClassicalPlanet,
    pub b: ClassicalPlanet,
    pub kind: String,
    pub has_ptolemaic_aspect: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DispositorGraph {
    pub edges: Vec<(ClassicalPlanet, ClassicalPlanet)>,
    pub sole_final_dispositor: Option<ClassicalPlanet>,
    pub multiple_final_dispositors: Vec<ClassicalPlanet>,
    pub mutual_reception_cycles: Vec<(ClassicalPlanet, ClassicalPlanet)>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TropicalDignityReport {
    pub jd_ut: f64,
    pub is_day_chart: bool,
    pub profiles: Vec<EssentialDignityProfile>,
    pub mutual_receptions: Vec<MutualReception>,
    pub dispositor_graph: DispositorGraph,
}

fn has_ptolemaic_orb(lon_a: f64, lon_b: f64) -> bool {
    let d = shortest_separation_deg(lon_a, lon_b);
    [0.0, 60.0, 90.0, 120.0, 180.0].iter().any(|&ang| (d - ang).abs() <= 6.0)
}

pub fn evaluate_tropical_dignity(
    analysis: &FullChartAnalysis,
    cfg: &TropicalDignityConfig,
) -> Result<TropicalDignityReport, String> {
    let mut lons = [0.0f64; 7];
    let mut spds = [0.0f64; 7];
    let mut houses = [1u8; 7];
    for p_kind in ClassicalPlanet::ALL {
        let nm = p_kind.name();
        let row = analysis
            .planets
            .iter()
            .find(|b| b.name.eq_ignore_ascii_case(nm))
            .ok_or_else(|| format!("Missing {nm} for Tropical dignity evaluation"))?;
        lons[p_kind.idx()] = mod_360(row.lon);
        spds[p_kind.idx()] = row.speed_lon;
        houses[p_kind.idx()] = row.house;
    }

    let sun_lon = lons[0];
    let moon_lon = lons[1];
    let asc = mod_360(analysis.asc);
    let mut mut_recs = Vec::new();

    for i in 0..7 {
        for j in (i + 1)..7 {
            let a = ClassicalPlanet::ALL[i];
            let b = ClassicalPlanet::ALL[j];
            let sa = ((lons[i] / 30.0).floor() as usize) % 12;
            let sb = ((lons[j] / 30.0).floor() as usize) % 12;
            let dom_ab = a.owns_sign(sb) && b.owns_sign(sa);
            let ex_ab = a.exalt_sign_and_deg().0 == sb && b.exalt_sign_and_deg().0 == sa;
            let mix_ab = (a.owns_sign(sb) && b.exalt_sign_and_deg().0 == sa)
                || (b.owns_sign(sa) && a.exalt_sign_and_deg().0 == sb);
            let trip_has = |t: (ClassicalPlanet, ClassicalPlanet, Option<ClassicalPlanet>), x: ClassicalPlanet| -> bool {
                t.0 == x || t.1 == x || t.2 == Some(x)
            };
            let min_ab = (bounds_ruler(lons[i], cfg.bounds) == b && bounds_ruler(lons[j], cfg.bounds) == a)
                || (trip_has(triplicity_lords(sa, cfg.triplicity), b) && trip_has(triplicity_lords(sb, cfg.triplicity), a));
            let kind = if dom_ab {
                Some("ByDomicile")
            } else if ex_ab {
                Some("ByExaltation")
            } else if mix_ab {
                Some("MixedMajor")
            } else if min_ab {
                Some("Minor")
            } else {
                None
            };
            if let Some(k) = kind {
                mut_recs.push(MutualReception {
                    a,
                    b,
                    kind: k.into(),
                    has_ptolemaic_aspect: has_ptolemaic_orb(lons[i], lons[j]),
                });
            }
        }
    }

    // Dispositor graph p -> domicile lord(sign_of(p))
    let signs: [usize; 7] = std::array::from_fn(|i| ((lons[i] / 30.0).floor() as usize) % 12);
    let edges: Vec<(ClassicalPlanet, ClassicalPlanet)> = ClassicalPlanet::ALL
        .into_iter()
        .map(|p| (p, sign_domicile_lord(signs[p.idx()])))
        .collect();
    let self_loops: Vec<ClassicalPlanet> = edges.iter().filter(|&&(u, v)| u == v).map(|&(u, _)| u).collect();
    let cycles: Vec<(ClassicalPlanet, ClassicalPlanet)> = edges
        .iter()
        .enumerate()
        .filter_map(|(idx, &(u, v))| {
            if u < v && edges.iter().any(|&(x, y)| x == v && y == u) {
                Some((u, v))
            } else {
                let _ = idx;
                None
            }
        })
        .collect();

    let mut profiles = Vec::with_capacity(7);
    for p in ClassicalPlanet::ALL {
        let i = p.idx();
        let lon = lons[i];
        let s = signs[i];
        let dom = p.owns_sign(s);
        let ex = p.exalt_sign_and_deg().0 == s;
        let trip = triplicity_lords(s, cfg.triplicity);
        let td = trip.0 == p;
        let tn = trip.1 == p;
        let tp = trip.2 == Some(p);
        let bl = bounds_ruler(lon, cfg.bounds);
        let fl = face_lord(lon);
        let bnd = bl == p;
        let fc = fl == p;
        let det = p.detriment_sign(s);
        let fl_deg = p.fall_sign() == s;
        let any_trip = if analysis.is_day_chart { td } else { tn };
        let active_trip = any_trip || tp;
        let any_ess = dom || ex || active_trip || bnd || fc;
        let peregrine = !any_ess;
        let mitigated = peregrine && mut_recs.iter().any(|m| m.a == p || m.b == p);

        let mut score = 0i32;
        if dom { score += 5; }
        if ex { score += 4; }
        if any_trip { score += 3; }
        if bnd { score += 2; }
        if fc { score += 1; }
        if det { score -= 5; }
        if fl_deg { score -= 4; }

        let oriental = signed_angle_diff_deg(sun_lon, lon) < 0.0;
        let p_diurnal = p.is_diurnal_sect().unwrap_or(oriental);
        let same_sect = p_diurnal == analysis.is_day_chart;
        let above_horizon = signed_angle_diff_deg(asc, lon) < 0.0;
        let same_hemi = above_horizon == (p_diurnal == analysis.is_day_chart);
        let sect_sign_ok = (s % 2 == 0) == p_diurnal;
        let sect_alignment = match (same_sect, same_hemi, sect_sign_ok) {
            (true, true, true) => SectAlignment::Hayz,
            (true, true, false) => SectAlignment::HalbhInSect,
            (false, false, _) => SectAlignment::ContraryToSect,
            _ => SectAlignment::Mixed,
        };

        let solar_sep = shortest_separation_deg(lon, sun_lon);
        let solar_proximity = if p == ClassicalPlanet::Sun {
            SolarProximityState::ChartSun
        } else if solar_sep <= 17.0 / 60.0 {
            SolarProximityState::Cazimi
        } else if solar_sep < 8.5 {
            SolarProximityState::Combust
        } else if solar_sep < 15.0 {
            SolarProximityState::UnderBeams
        } else {
            SolarProximityState::FreeOfSun
        };

        let spd = spds[i];
        let mean = p.mean_speed_deg_per_day();
        let speed_tier = if spd.abs() < mean * 0.05 {
            "Stationary"
        } else if spd < 0.0 {
            "Retrograde"
        } else if spd > mean * 1.1 {
            "Swift"
        } else if spd < mean * 0.9 {
            "Slow"
        } else {
            "Mean"
        }.to_string();

        // Bonification / Maltreatment: overcoming (-90° / -120° dexter), bodily enclosure by Mars & Saturn
        let overcoming_count = ClassicalPlanet::ALL
            .into_iter()
            .filter(|&other| {
                other != p && {
                    let delta = (signs[other.idx()] as i32 - s as i32).rem_euclid(12);
                    delta == 3 || delta == 4
                }
            })
            .count();
        let besieged = if p == Ma || p == Sa {
            false
        } else {
            let ma_lon = lons[Ma.idx()];
            let sa_lon = lons[Sa.idx()];
            let (ma_before, ma_after) = (mod_360(lon - ma_lon), mod_360(ma_lon - lon));
            let (sa_before, sa_after) = (mod_360(lon - sa_lon), mod_360(sa_lon - lon));
            let no_intervener = |d_before: f64, d_after: f64| -> bool {
                !ClassicalPlanet::ALL.into_iter().any(|o| {
                    o != p && o != Ma && o != Sa && {
                        let o_lon = lons[o.idx()];
                        mod_360(lon - o_lon) < d_before || mod_360(o_lon - lon) < d_after
                    }
                })
            };
            (ma_before <= 15.0 && sa_after <= 15.0 && no_intervener(ma_before, sa_after))
                || (sa_before <= 15.0 && ma_after <= 15.0 && no_intervener(sa_before, ma_after))
        };
        // Hellenistic kollēsis (adherence): Moon applying strictly within 3° behind/to planet p
        let adherence_moon = p != Mo && mod_360(lon - moon_lon) <= 3.0;

        profiles.push(EssentialDignityProfile {
            planet: p,
            lon_deg: lon,
            sign: s,
            sign_name: SIGN_NAMES[s].into(),
            house: houses[i],
            domicile: dom,
            exaltation: ex,
            triplicity_day: td,
            triplicity_night: tn,
            triplicity_participating: tp,
            bound: bnd,
            face: fc,
            detriment: det,
            fall: fl_deg,
            peregrine,
            mitigated_by_mutual_reception: mitigated,
            bound_lord: bl,
            face_lord: fl,
            in_joy: houses[i] == p.joy_house(),
            score,
            sect_alignment,
            solar_proximity,
            in_own_chariot: dom || ex,
            oriental,
            speed_tier,
            overcoming_count,
            besieged,
            adherence_moon,
        });
    }

    let sole_final_dispositor = if self_loops.len() == 1 {
        let root = self_loops[0];
        let all_converge = (0..7).all(|start_idx| {
            let mut cur = ClassicalPlanet::ALL[start_idx];
            for _ in 0..7 {
                cur = edges[cur.idx()].1;
            }
            cur == root
        });
        if all_converge { Some(root) } else { None }
    } else {
        None
    };

    Ok(TropicalDignityReport {
        jd_ut: analysis.jd_ut,
        is_day_chart: analysis.is_day_chart,
        profiles,
        mutual_receptions: mut_recs,
        dispositor_graph: DispositorGraph {
            edges,
            sole_final_dispositor,
            multiple_final_dispositors: if self_loops.len() > 1 { self_loops } else { Vec::new() },
            mutual_reception_cycles: cycles,
        },
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bounds_greater_years_checksums_are_exact() {
        let sum_for = |tbl: &[[(ClassicalPlanet, u8); 5]; 12]| {
            let mut sums = [0u32; 7];
            for sign_row in tbl {
                let mut prev = 0u8;
                for &(lord, end) in sign_row {
                    sums[lord.idx()] += (end - prev) as u32;
                    prev = end;
                }
                assert_eq!(prev, 30);
            }
            (sums[Sa.idx()], sums[Ju.idx()], sums[Ma.idx()], sums[Ve.idx()], sums[Me.idx()])
        };
        assert_eq!(sum_for(&EGYPTIAN_BOUNDS), (57, 79, 66, 82, 76));
        assert_eq!(sum_for(&CRITICAL_GREEK_BOUNDS), (57, 79, 66, 82, 76));
        assert_eq!(sum_for(&LILLY_BOUNDS), (57, 80, 65, 82, 76));
    }

    #[test]
    fn batch_c_dignity_exalt_ptolemaic_besieged_dispositor_speed_and_moon_adherence() {
        // 1. Jupiter exaltation = 15° Cancer (105°); Libra Greek bounds order Me before Ju
        assert_eq!(Ju.exalt_sign_and_deg(), (3, 105.0));
        assert_eq!(CRITICAL_GREEK_BOUNDS[6], [(Sa, 6), (Ve, 11), (Me, 16), (Ju, 24), (Ma, 30)]);

        // 2. PtolemaicLilly triplicity has no participating ruler
        assert_eq!(triplicity_lords(0, TriplicityProfile::PtolemaicLilly), (Su, Ju, None));
        assert_eq!(triplicity_lords(3, TriplicityProfile::PtolemaicLilly), (Ma, Ma, None));

        // 3. Evaluate full chart dignity and verify negative-stationary + disconnected dispositor + besieged + kollesis
        let mut chart = crate::analysis::compute_full_chart_analysis(
            2451545.25, 40.7128, -74.0060, "W", None, &[],
        )
        .unwrap();
        // Force Venus 15° Ari besieged by Mars 10° Ari and Saturn 20° Ari (bodily enclosure!)
        // Moon at 28° Pisces (358°) applying to Mercury at 0° Aries (0°) while Venus 15° Ari is flanked by Ma/Sa,
        // and Jupiter in Sagittarius (self-loop) while Sun in Taurus <-> Venus in Ari (Wait: Ari ruled by Ma -> not mutual loop; make Me in Tau <-> Ve in Vir!)
        for p in &mut chart.planets {
            match p.name.as_str() {
                "Sun" => { p.lon = 130.0; p.speed_lon = 0.98; } // Leo (Sun self-loop)
                "Moon" => { p.lon = 359.0; p.speed_lon = 13.0; } // 29° Pisces -> applying to 0° Ari
                "Mercury" => { p.lon = 160.0; p.speed_lon = -0.01; } // 10° Virgo (stationary despite negative speed! Ruled by Me) -> make 40° Tau (ruled by Ve)
                "Venus" => { p.lon = 15.0; p.speed_lon = 1.0; } // 15° Ari -> ruled by Ma
                "Mars" => { p.lon = 10.0; p.speed_lon = 0.5; } // 10° Ari -> ruled by Ma (Mars self-loop too unless Ma in Pis)
                "Jupiter" => { p.lon = 255.0; p.speed_lon = 0.08; } // Sag
                "Saturn" => { p.lon = 20.0; p.speed_lon = 0.03; } // 20° Ari
                _ => {}
            }
        }
        // Make Sun sole self-loop, while Venus (45° Tau) <-> Mercury (75° Gem)? Wait: Ve owns Tau (1), Me owns Gem (2), so Me in Tau & Ve in Gem!
        // Wait for besieged check separately:
        let rep_bes = evaluate_tropical_dignity(&chart, &TropicalDignityConfig::default()).unwrap();
        let ve = rep_bes.profiles.iter().find(|p| p.planet == Ve).unwrap();
        assert!(ve.besieged, "Venus at 15 Ari between Mars 10 Ari and Saturn 20 Ari must be besieged");
        let me = rep_bes.profiles.iter().find(|p| p.planet == Me).unwrap();
        assert_eq!(me.speed_tier, "Stationary");

        // Now test Moon adherence (applying vs separating) & disconnected dispositor graph:
        // Place Sun in Leo (130), Me in Taurus (40), Ve in Gemini (70) [Ve <-> Me mutual reception!], Mo at 38 (2° behind Me, applying), Ju at 200 (Lib, ruled by Ve), Ma at 15 (Ari -> Sa? no Ma self loop -> put Ma in Sag -> Ju -> Lib -> Ve!), Sa at 260 (Sag -> Ju -> Ve!)
        for p in &mut chart.planets {
            match p.name.as_str() {
                "Sun" => { p.lon = 130.0; p.speed_lon = 0.98; } // Leo -> Sun self loop
                "Moon" => { p.lon = 38.0; p.speed_lon = 13.0; } // 8° Tau (2° behind Me@40, 2° ahead of Ju@36? wait check separating!)
                "Mercury" => { p.lon = 40.0; p.speed_lon = 1.1; } // Tau -> Ve
                "Venus" => { p.lon = 70.0; p.speed_lon = 1.0; } // Gem -> Me
                "Mars" => { p.lon = 17.0; p.speed_lon = 0.5; } // Ari -> Ma -> wait put Mars in Gem (75 -> Me)!
                "Jupiter" => { p.lon = 36.0; p.speed_lon = 0.08; } // Tau -> Ve (6° behind Moon, Moon already separated from Ju!)
                "Saturn" => { p.lon = 45.0; p.speed_lon = 0.03; } // Tau -> Ve
                _ => {}
            }
        }
        for p in &mut chart.planets {
            if p.name == "Mars" {
                p.lon = 75.0; // Gem -> Me
            }
        }
        let rep_cyc = evaluate_tropical_dignity(&chart, &TropicalDignityConfig::default()).unwrap();
        assert!(
            rep_cyc.dispositor_graph.sole_final_dispositor.is_none(),
            "Sun in Leo must NOT be sole_final_dispositor when Ve<->Me form a disconnected cycle"
        );
        let me2 = rep_cyc.profiles.iter().find(|p| p.planet == Me).unwrap();
        let ju2 = rep_cyc.profiles.iter().find(|p| p.planet == Ju).unwrap();
        assert!(me2.adherence_moon, "Moon 38° applying within 2° to Mercury 40°");
        assert!(!ju2.adherence_moon, "Moon 38° separating 2° past Jupiter 36° must NOT set adherence_moon");
    }
}
