CODEX BRIEF: Lunations Module + OOB + Void-of-Course

Audience: Codex / Compiler-facing detailed spec
Purpose: Translate astrological logic into unambiguous computation steps
Style: Precise, engineering-first, implementation-agnostic
Scope:

Lunation detection (New/Full)

Eclipse tagging

Prenatal lunations scan

LunationContext system

Out-of-bounds (OOB) detection

Moon void-of-course detection (Hellenistic definition)

1. Primary Goal of the Lunations Module

Create a Rust module (lunations.rs) that can:

Scan a date range for:

New Moons

Full Moons

Solar Eclipses

Lunar Eclipses

Identify contextual relationships between any given timestamp and:

The lunation cycle it sits inside

The sign-based or axis-based lunations it “calls back” to

Relevant eclipses

Prenatal lunations before birth

Provide an API that returns a LunationContext struct containing all relevant linked lunations for a given timestamp.

This needs to compute on demand, not stored in case files.

2. Required Data Structures

Codex must generate these approximately:

pub enum LunationKind {
    New,
    Full,
    SolarEclipse,
    LunarEclipse,
}

pub struct Lunation {
    pub jd: f64,
    pub kind: LunationKind,
    pub ecliptic_longitude: f64,
    pub sign: u8, // 0..11
    pub is_eclipse: bool,
    pub node_orb: f32,  // distance to node, in degrees
}

pub struct LunationLink {
    pub kind: LunationLinkKind,
    pub lunation: Lunation,
    pub orb_days: f32,
}

pub struct LunationContext {
    pub event_jd: f64,
    pub links: Vec<LunationLink>,
}

3. How to Detect Lunations
3.1. Inputs required

legacy ephemeris vector calls for:

Sun longitude

Moon longitude

Moon latitude OR Node longitude (for eclipse detection)

3.2. Root-finding logic (New / Full)

Define:

phase(t) = normalize( MoonLong(t) - SunLong(t) )


Lunation targets:

New Moon: phase(t) == 0°

Full Moon: phase(t) == 180°

Algorithm:

Step through JD range in 1-day increments (or 0.5 days).

For each day, check when phase(t) crosses:

0° ± some bracket (for New)

180° ± some bracket (for Full)

When a crossing is detected, perform a refinement:

Binary search

Or Newton’s method (preferred if longitudes are continuous enough)

Construct a Lunation struct with:

Exact JD solution

Moon longitude at that moment

Sign = floor(longitude / 30°)

Eclipse tagging (below)

3.3. Eclipse tagging (important)

A lunation is an eclipse when the Sun/Moon conjunction/opposition occurs near the lunar nodes.

Codex must determine node_orb:

node_orb = abs( MoonLatitude(t) ) 
// or abs(normalize(MoonLong(t) - NodeLongMean(t)))


Tag rules:

Solar Eclipse: New Moon AND node_orb < threshold

Lunar Eclipse: Full Moon AND node_orb < threshold

Threshold:

Use 1.5° as default

Later configurable

4. Prenatal Lunations Algorithm

For a natal birth JD:

Define window:

[birth_jd - 370, birth_jd]


Run scan_lunations() over that window.

Filter lunations where jd < birth_jd.

Extract:

Last New Moon

Last Full Moon

Last few eclipses

Store as a small list (3–7 items).

These are static, small, safe to store in the case file.

5. Building LunationContext for Any Timestamp

Function signature:

pub fn build_lunation_context(
    jd_event: f64,
    natal: Option<&NatalChart>,
    prenatal: Option<&[Lunation]>,
    cache: &mut LunationCache
) -> LunationContext


Algorithm:

Scan local window:
[jd_event - 40, jd_event + 40]

Find last New before event

Find nearest Full relative to event’s position in the cycle

Find sign-based callbacks:

Determine event sign (from Sun or from the chart being viewed)

Search backwards up to 300–400 days for:

New Moon in that sign

Eclipse on that axis

Attach prenatal lunations (if provided).

Build the LunationContext { links }.

6. Out-of-Bounds (OOB) Detection
Definition for Codex

A planet is out of bounds when its declination exceeds the Sun’s maximum declination.

Rule:
OOB if abs(declination) > 23.439°  // obliquity of the ecliptic


Footnotes:

This value varies slightly but fixed constant is acceptable.

Codex must use legacy ephemeris declination output (vectorized).

API Suggestion
pub fn is_out_of_bounds(planet: PlanetId, jd: f64) -> bool {
    let decl = get_declination(planet, jd);
    decl.abs() > MAX_DECL
}

7. Void-of-Course Moon (Hellenistic Definition)

This must be unambiguous.

Definition (Hellenistic)

Moon is Void-of-Course when:

After its last application to any classical planet (Sun, Mercury–Saturn) by Ptolemaic aspect,

It makes no further applying aspects before leaving the current sign.

Codex must implement:

Step 1 — Determine Moon’s current sign
current_sign = floor(MoonLong(jd) / 30)
sign_end_long = (current_sign + 1) * 30

Step 2 — Predict Moon’s path until sign end

Increment timestep:

10 minutes, or

1 arcminute of motion

Step 3 — For each classical planet:

Aspect targets (geocentric longitude):

Conjunction (0°)

Sextile (60°)

Square (90°)

Trine (120°)

Opposition (180°)

Step 4 — Check for applying aspects before MoonLong ≥ sign_end_long

An applying aspect exists if:

delta = normalize(planet_long - moon_long)
if delta decreasing in absolute value  
and near an aspect angle within tolerance (say 1°)  
then application = true


If none of these conditions are met before the Moon exits the sign →
void_of_course = true.

Codex Implementation:
pub fn is_moon_void_of_course(jd: f64) -> bool {
    // uses a forward-scan until the Moon crosses next sign boundary
}

8. What Codex Must Generate (Summary)
Core module:

src/lunations.rs:

scan_lunations(jd_start, jd_end)

Lunation root-finder

Eclipse detection

Sign/axis classification

Prenatal lunation finder

LunationContext builder

Caching helpers

Support utilities:

is_out_of_bounds(planet, jd)

is_moon_void_of_course(jd)

Expected dependencies:

Vectorized legacy ephemeris calls (your patched swe_vec)

Degree normalization utilities

Node longitude or Moon latitude API

House/sign determination helpers