//! Human Design bodygraph: a modern (1987) synthesis, offered as a hidden lens.
//!
//! Two moments are read on the tropical ecliptic: birth ("personality") and the moment the
//! Sun stood 88° earlier ("design"). Each longitude falls in one of 64 gates of 5.625°.
//! Gates sit in nine centres; two gates joined by a channel define both its centres.

use std::ffi::c_char;

use laminar_one::bindings::{SEFLG_SPEED, SEFLG_SWIEPH, swe_calc_ut};
use serde::{Deserialize, Serialize};

/// Gate order along the ecliptic, starting at 302° (2° Aquarius).
const GATE_ORDER: [u8; 64] = [
    41, 19, 13, 49, 30, 55, 37, 63, 22, 36, 25, 17, 21, 51, 42, 3, 27, 24, 2, 23, 8, 20, 16, 35, 45, 12, 15, 52, 39, 53, 62,
    56, 31, 33, 7, 4, 29, 59, 40, 64, 47, 6, 46, 18, 48, 57, 32, 50, 28, 44, 1, 43, 14, 34, 9, 5, 26, 11, 10, 58, 38, 54,
    61, 60,
];
const WHEEL_START: f64 = 302.0;
const GATE_WIDTH: f64 = 5.625;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Center {
    Head,
    Ajna,
    Throat,
    G,
    Heart,
    Sacral,
    SolarPlexus,
    Spleen,
    Root,
}
use Center::*;

const CENTERS: [(Center, &[u8]); 9] = [
    (Head, &[64, 61, 63]),
    (Ajna, &[47, 24, 4, 17, 43, 11]),
    (Throat, &[62, 23, 56, 35, 12, 45, 33, 8, 31, 20, 16]),
    (G, &[7, 1, 13, 25, 46, 2, 15, 10]),
    (Heart, &[21, 40, 26, 51]),
    (Sacral, &[5, 14, 29, 59, 9, 3, 42, 27, 34]),
    (SolarPlexus, &[6, 37, 22, 36, 30, 55, 49]),
    (Spleen, &[48, 57, 44, 50, 32, 28, 18]),
    (Root, &[53, 60, 52, 19, 39, 41, 58, 38, 54]),
];

const CHANNELS: [[u8; 2]; 36] = [
    [1, 8], [2, 14], [3, 60], [4, 63], [5, 15], [6, 59], [7, 31], [9, 52], [10, 20], [10, 34], [10, 57], [11, 56],
    [12, 22], [13, 33], [16, 48], [17, 62], [18, 58], [19, 49], [20, 34], [20, 57], [21, 45], [23, 43], [24, 61],
    [25, 51], [26, 44], [27, 50], [28, 38], [29, 46], [30, 41], [32, 54], [34, 57], [35, 36], [37, 40], [39, 55],
    [42, 53], [47, 64],
];

const MOTORS: [Center; 4] = [Sacral, Heart, SolarPlexus, Root];

/// Gate and line (1..=6) for a tropical ecliptic longitude.
pub fn gate_line(lon_deg: f64) -> (u8, u8) {
    let off = (lon_deg - WHEEL_START).rem_euclid(360.0);
    let idx = ((off / GATE_WIDTH) as usize).min(63);
    let line = (((off - idx as f64 * GATE_WIDTH) / (GATE_WIDTH / 6.0)) as u8 + 1).clamp(1, 6);
    (GATE_ORDER[idx], line)
}

pub fn center_of_gate(gate: u8) -> Center {
    CENTERS.iter().find(|(_, g)| g.contains(&gate)).map(|(c, _)| *c).expect("gate 1..=64")
}

fn ci(c: Center) -> usize {
    CENTERS.iter().position(|(x, _)| *x == c).unwrap()
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Activation {
    pub body: String,
    pub lon: f64,
    pub gate: u8,
    pub line: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CrossGates {
    pub personality_sun: u8,
    pub personality_earth: u8,
    pub design_sun: u8,
    pub design_earth: u8,
    pub angle: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Bodygraph {
    pub design_jd_ut: f64,
    pub personality: Vec<Activation>,
    pub design: Vec<Activation>,
    pub active_gates: Vec<u8>,
    pub defined_channels: Vec<[u8; 2]>,
    pub defined_centers: Vec<Center>,
    pub open_centers: Vec<Center>,
    pub hd_type: String,
    pub authority: String,
    pub definition: String,
    pub profile: String,
    pub incarnation_cross: CrossGates,
}

fn activations(side: &[(String, f64)]) -> Vec<Activation> {
    side.iter()
        .map(|(body, lon)| {
            let (gate, line) = gate_line(*lon);
            Activation { body: body.clone(), lon: lon.rem_euclid(360.0), gate, line }
        })
        .collect()
}

/// The bodygraph from (body, tropical longitude) pairs for both moments.
pub fn bodygraph(personality: &[(String, f64)], design: &[(String, f64)], design_jd_ut: f64) -> Bodygraph {
    let (pers, des) = (activations(personality), activations(design));
    let mut active: Vec<u8> = pers.iter().chain(&des).map(|a| a.gate).collect();
    active.sort_unstable();
    active.dedup();
    let channels: Vec<[u8; 2]> = CHANNELS.iter().copied().filter(|c| c.iter().all(|g| active.contains(g))).collect();

    // Union-find over the nine centres, joined by defined channels.
    let mut parent: [usize; 9] = std::array::from_fn(|i| i);
    fn root(p: &mut [usize; 9], mut i: usize) -> usize {
        while p[i] != i {
            p[i] = p[p[i]];
            i = p[i];
        }
        i
    }
    let mut defined = [false; 9];
    for c in &channels {
        let (a, b) = (ci(center_of_gate(c[0])), ci(center_of_gate(c[1])));
        defined[a] = true;
        defined[b] = true;
        let (ra, rb) = (root(&mut parent, a), root(&mut parent, b));
        parent[ra] = rb;
    }
    let mut connected = |a: Center, b: Center| defined[ci(a)] && defined[ci(b)] && root(&mut parent, ci(a)) == root(&mut parent, ci(b));
    let motor_to_throat = MOTORS.iter().any(|&m| connected(m, Throat));
    let g_to_throat = connected(G, Throat);
    let is = |c: Center| defined[ci(c)];
    let has = |c: [u8; 2]| channels.contains(&c);

    let hd_type = match (defined.iter().any(|d| *d), is(Sacral), motor_to_throat) {
        (false, _, _) => "Reflector",
        (_, true, true) => "Manifesting Generator",
        (_, true, false) => "Generator",
        (_, false, true) => "Manifestor",
        _ => "Projector",
    };
    let authority = if hd_type == "Reflector" {
        "Lunar"
    } else if is(SolarPlexus) {
        "Emotional"
    } else if is(Sacral) {
        "Sacral"
    } else if is(Spleen) {
        "Splenic"
    } else if is(Heart) && has([21, 45]) {
        "Ego Manifested"
    } else if is(Heart) && has([25, 51]) {
        "Ego Projected"
    } else if g_to_throat {
        "Self-Projected"
    } else {
        "Mental (outer authority)"
    };
    let mut roots: Vec<usize> = (0..9).filter(|&i| defined[i]).map(|i| root(&mut parent, i)).collect();
    roots.sort_unstable();
    roots.dedup();
    let definition = ["None", "Single", "Split", "Triple Split", "Quadruple Split"][roots.len().min(4)];

    let find = |side: &[Activation], body: &str| side.iter().find(|a| a.body == body).map(|a| (a.gate, a.line));
    let (ps, pe, ds, de) = (find(&pers, "Sun"), find(&pers, "Earth"), find(&des, "Sun"), find(&des, "Earth"));
    let profile = match (ps, ds) {
        (Some(p), Some(d)) => format!("{}/{}", p.1, d.1),
        _ => "?".into(),
    };
    let angle = match ps.map(|p| p.1) {
        _ if profile == "4/1" => "Juxtaposition",
        Some(5 | 6) => "Left Angle",
        _ => "Right Angle",
    };
    let g = |x: Option<(u8, u8)>| x.map_or(0, |v| v.0);

    Bodygraph {
        design_jd_ut,
        personality: pers.clone(),
        design: des.clone(),
        active_gates: active,
        defined_channels: channels,
        defined_centers: CENTERS.iter().filter(|(c, _)| is(*c)).map(|(c, _)| *c).collect(),
        open_centers: CENTERS.iter().filter(|(c, _)| !is(*c)).map(|(c, _)| *c).collect(),
        hd_type: hd_type.into(),
        authority: authority.into(),
        definition: definition.into(),
        profile,
        incarnation_cross: CrossGates {
            personality_sun: g(ps),
            personality_earth: g(pe),
            design_sun: g(ds),
            design_earth: g(de),
            angle: angle.into(),
        },
    }
}

// ── Ephemeris ───────────────────────────────────────────────────────────────

/// (body name, engine id); Earth and the South Node are opposite the Sun and North Node.
const BODIES: [(&str, i32); 11] = [
    ("Sun", 0), ("Moon", 1), ("North Node", 11), ("Mercury", 2), ("Venus", 3), ("Mars", 4), ("Jupiter", 5),
    ("Saturn", 6), ("Uranus", 7), ("Neptune", 8), ("Pluto", 9),
];

fn calc(jd_ut: f64, id: i32) -> Result<[f64; 6], String> {
    let mut xx = [0.0f64; 6];
    let mut serr = [0 as c_char; 256];
    if unsafe { swe_calc_ut(jd_ut, id, (SEFLG_SWIEPH | SEFLG_SPEED) as i32, xx.as_mut_ptr(), serr.as_mut_ptr()) } < 0 {
        let msg = unsafe { std::ffi::CStr::from_ptr(serr.as_ptr()) }.to_string_lossy().into_owned();
        return Err(format!("body {id} at JD {jd_ut}: {msg}"));
    }
    Ok(xx)
}

fn moment(jd_ut: f64) -> Result<Vec<(String, f64)>, String> {
    let mut out = Vec::with_capacity(13);
    for (name, id) in BODIES {
        let lon = calc(jd_ut, id)?[0];
        out.push((name.to_string(), lon));
        match name {
            "Sun" => out.push(("Earth".into(), (lon + 180.0).rem_euclid(360.0))),
            "North Node" => out.push(("South Node".into(), (lon + 180.0).rem_euclid(360.0))),
            _ => {}
        }
    }
    Ok(out)
}

/// The moment before `jd_ut` when the apparent Sun stood exactly 88° of longitude earlier.
pub fn design_moment(jd_ut: f64) -> Result<f64, String> {
    let target = calc(jd_ut, 0)?[0] - 88.0;
    let mut jd = jd_ut - 88.0 / 0.9856;
    for _ in 0..20 {
        let x = calc(jd, 0)?;
        let err = ((x[0] - target + 540.0).rem_euclid(360.0)) - 180.0;
        if err.abs() < 1e-7 {
            return Ok(jd);
        }
        jd -= err / x[3];
    }
    Err("design moment did not converge".into())
}

pub fn compute_human_design(jd_ut: f64) -> Result<Bodygraph, String> {
    let design_jd = design_moment(jd_ut)?;
    Ok(bodygraph(&moment(jd_ut)?, &moment(design_jd)?, design_jd))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn start_of(gate: u8) -> f64 {
        WHEEL_START + GATE_ORDER.iter().position(|g| *g == gate).unwrap() as f64 * GATE_WIDTH
    }

    fn chart(gates: &[u8]) -> Bodygraph {
        let side: Vec<(String, f64)> = gates.iter().map(|g| ("X".to_string(), start_of(*g) + 0.1)).collect();
        bodygraph(&side, &side, 0.0)
    }

    #[test]
    fn wheel_and_tables_are_consistent() {
        assert_eq!(gate_line(302.0), (41, 1));
        assert_eq!(gate_line(358.25001).0, 25);
        assert_eq!(gate_line(3.9).0, 17);
        assert_eq!(gate_line(224.25), (1, 2));
        assert_eq!(gate_line(301.999).0, 60);
        assert_eq!(gate_line(302.0 + 5.6).1, 6);
        assert_eq!(gate_line(43.3).0, 2);
        let mut all: Vec<u8> = GATE_ORDER.to_vec();
        all.sort_unstable();
        assert_eq!(all, (1..=64).collect::<Vec<u8>>());
        for g in 1..=64u8 {
            assert_eq!(CENTERS.iter().filter(|(_, gs)| gs.contains(&g)).count(), 1, "gate {g}");
        }
        for c in CHANNELS {
            assert_ne!(center_of_gate(c[0]), center_of_gate(c[1]), "{c:?}");
        }
    }

    #[test]
    fn types_authorities_and_definition() {
        let t = |g: &[u8]| {
            let b = chart(g);
            (b.hd_type, b.authority, b.definition)
        };
        let s = |a: &str, b: &str, c: &str| (a.to_string(), b.to_string(), c.to_string());
        assert_eq!(t(&[34, 20]), s("Manifesting Generator", "Sacral", "Single"));
        assert_eq!(t(&[59, 6]), s("Generator", "Emotional", "Single"));
        assert_eq!(t(&[1, 8]), s("Projector", "Self-Projected", "Single"));
        assert_eq!(t(&[21, 45]), s("Manifestor", "Ego Manifested", "Single"));
        assert_eq!(t(&[41, 1, 13]), s("Reflector", "Lunar", "None"));
        assert_eq!(t(&[20, 34, 24, 61]), s("Manifesting Generator", "Sacral", "Split"));
        assert_eq!(t(&[24, 61, 11, 56]), s("Projector", "Mental (outer authority)", "Single"));
        // Root motor reaches the Throat through Spleen: 18-58 then 16-48.
        assert_eq!(t(&[18, 58, 16, 48]).0, "Manifestor");
    }

    #[test]
    fn design_moment_is_88_degrees_of_sun_earlier() {
        let jd = 2_451_545.0;
        let d = design_moment(jd).unwrap();
        let diff = (calc(jd, 0).unwrap()[0] - calc(d, 0).unwrap()[0]).rem_euclid(360.0);
        assert!((diff - 88.0).abs() < 1e-6, "{diff}");
        assert!((85.0..95.0).contains(&(jd - d)), "{}", jd - d);
        let b = compute_human_design(jd).unwrap();
        assert_eq!(b.personality.len(), 13);
        assert_eq!(b.design.len(), 13);
        // 2000-01-01 12:00 UT: the Sun at ~280.4° is in gate 38 (from 279.5°), line 1.
        let sun = &b.personality[0];
        assert_eq!((sun.body.as_str(), sun.gate, sun.line), ("Sun", 38, 1));
        let earth = b.personality.iter().find(|a| a.body == "Earth").unwrap();
        assert_eq!(earth.gate, 39);
    }
}
