use chrono::{Datelike, Duration, NaiveDateTime, Timelike};
use serde::{Deserialize, Serialize};

use crate::zodiac::Sign;
use laminar_one::bindings::{swe_julday, SE_GREG_CAL};

/// Julian Day (UT) for a NaiveDateTime already known to be UTC — every
/// `ZRPeriod` boundary is, since the whole ZR tree is built from a chart's
/// UT `start` moment. Lets GUI/daemon clients request subperiods of any
/// period they already have without a lossy date-string round-trip.
fn ndt_to_jd(ndt: NaiveDateTime) -> f64 {
    let h_f = ndt.hour() as f64
        + ndt.minute() as f64 / 60.0
        + ndt.second() as f64 / 3600.0
        + ndt.nanosecond() as f64 / 3_600_000_000_000.0;
    unsafe {
        swe_julday(ndt.year(), ndt.month() as i32, ndt.day() as i32, h_f, SE_GREG_CAL as i32)
    }
}

/// Classical (domicile) planetary rulers.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Planet {
    Moon,
    Mercury,
    Venus,
    Sun,
    Mars,
    Jupiter,
    Saturn,
}

/// Symbolic Egyptian year used for Zodiacal Releasing.
const ZR_YEAR_DAYS: i64 = 360;
const SECONDS_PER_DAY: i64 = 86_400;

/// Major period lengths in symbolic years (all integer), by planetary ruler.
/// (Kept for reference; we primarily use sign_period_years below.)
pub fn planetary_period_years(p: Planet) -> i64 {
    match p {
        Planet::Moon => 25,
        Planet::Mercury => 20,
        Planet::Venus => 8,
        Planet::Sun => 19,
        Planet::Mars => 15,
        Planet::Jupiter => 12,
        Planet::Saturn => 30,
    }
}

/// Sign → Ruler (domicile scheme)
pub fn ruler_of(sign: Sign) -> Planet {
    use Planet::*;
    use Sign::*;

    match sign {
        Aries | Scorpio => Mars,
        Taurus | Libra => Venus,
        Gemini | Virgo => Mercury,
        Cancer => Moon,
        Leo => Sun,
        Sagittarius | Pisces => Jupiter,
        Capricorn | Aquarius => Saturn,
    }
}

/// Convert integer symbolic years → exact seconds (360-day year).
#[inline]
fn symbolic_years_to_seconds(years: i64) -> i64 {
    years * ZR_YEAR_DAYS * SECONDS_PER_DAY
}

/// Convert span in (possibly fractional) symbolic years → Duration.
/// This is only used to define how far out we compute,
/// not for the internal stepping of periods.
fn span_years_to_duration(span_years: f64) -> Duration {
    let total_days = span_years * ZR_YEAR_DAYS as f64;
    let total_seconds = (total_days * SECONDS_PER_DAY as f64).round() as i64;
    Duration::seconds(total_seconds)
}

/// One ZR period at any level.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ZRPeriod {
    /// Level of period (1, 2, 3, 4).
    pub level: u8,
    /// Index 0–∞ within the cycle of its parent.
    /// For L1, this is the index within the L1 sequence.
    pub index: u8,
    pub sign: Sign,
    pub ruler: Planet,
    pub start: NaiveDateTime,
    pub end: NaiveDateTime,
    /// `start`/`end` as Julian Days (UT) — pass these straight back to
    /// request this period's own subperiods (see
    /// `ops::zr_subperiods_for_period`), rather than re-parsing the
    /// human-readable `start`/`end` strings.
    pub start_jd: f64,
    pub end_jd: f64,
    /// Index into the parent level's Vec (L1 parent for L2, etc.).
    /// None for L1.
    pub parent: Option<usize>,
    /// True if this period begins with a Loosing of the Bond
    /// (either classical L1 Cancer/Capricorn, or sublevel LB
    /// when returning to the parent sign triggers a jump to the opposite).
    pub is_lob: bool,
    /// 1-based whole-sign house from the chart's Lot of Fortune (`1..=12`).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fortune_house: Option<u8>,
    /// True when the period's sign falls in an angular whole-sign place (1/4/7/10) from Fortune.
    #[serde(default)]
    pub is_peak: bool,
    /// True when cadent from Fortune (3/6/9/12), preparing the shift into a Peak angle.
    #[serde(default)]
    pub is_pre_peak: bool,
    /// True when succedent from Fortune (2/5/8/11), sustaining aftermath of a Peak.
    #[serde(default)]
    pub is_post_peak: bool,
    /// True when immediately preceding a Peak (angular from Fortune) or Loosing-of-the-Bond period.
    #[serde(default)]
    pub is_foreshadowing: bool,
}

/// Full ZR result bundle
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ZRResult {
    pub l1: Vec<ZRPeriod>,
    pub l2: Vec<ZRPeriod>,
    pub l3: Vec<ZRPeriod>,
    pub l4: Vec<ZRPeriod>,
    pub l5: Vec<ZRPeriod>,
    pub l6: Vec<ZRPeriod>,
    pub l7: Vec<ZRPeriod>,
    pub l8: Vec<ZRPeriod>,
}

/// Major period lengths in symbolic years (all integer), based on Sign.
pub fn sign_period_years(s: Sign) -> i64 {
    match s {
        Sign::Aries => 15,       // Mars
        Sign::Taurus => 8,       // Venus
        Sign::Gemini => 20,      // Mercury
        Sign::Cancer => 25,      // Moon
        Sign::Leo => 19,         // Sun
        Sign::Virgo => 20,       // Mercury
        Sign::Libra => 8,        // Venus
        Sign::Scorpio => 15,     // Mars
        Sign::Sagittarius => 12, // Jupiter
        Sign::Capricorn => 27,   // Saturn (Capricorn)
        Sign::Aquarius => 30,    // Saturn (Aquarius)
        Sign::Pisces => 12,      // Jupiter
    }
}

/// Opposite sign (180° away).
fn opposite_sign(sign: Sign) -> Sign {
    use Sign::*;
    match sign {
        Aries => Libra,
        Taurus => Scorpio,
        Gemini => Sagittarius,
        Cancer => Capricorn,
        Leo => Aquarius,
        Virgo => Pisces,
        Libra => Aries,
        Scorpio => Taurus,
        Sagittarius => Gemini,
        Capricorn => Cancer,
        Aquarius => Leo,
        Pisces => Virgo,
    }
}

/// Compute L1 major periods.
/// - `start`: birth datetime (or lot activation datetime)
/// - `lot_sign`: sign of the Lot
/// - `span_years`: how many symbolic years to generate out to
///
/// L1 follows zodiacal order linearly.
/// Note: Classical Loosing of the Bond (Cancer <-> Capricorn) does NOT apply to L1.
pub fn compute_l1(start: NaiveDateTime, lot_sign: Sign, span_years: f64) -> Vec<ZRPeriod> {
    let mut out = Vec::new();

    let mut current_dt = start;
    let target_end = start + span_years_to_duration(span_years);

    // Start from the Lot’s sign; first period is never an LoB.
    let mut current_sign = lot_sign;
    let mut current_is_lob = false;

    while current_dt < target_end {
        let years = sign_period_years(current_sign);
        let period_secs = symbolic_years_to_seconds(years);
        let period_dur = Duration::seconds(period_secs);

        let mut end_dt = current_dt + period_dur;
        if end_dt > target_end {
            end_dt = target_end;
        }

        out.push(ZRPeriod {
            level: 1,
            index: out.len() as u8,
            sign: current_sign,
            ruler: ruler_of(current_sign),
            start: current_dt,
            end: end_dt,
            start_jd: ndt_to_jd(current_dt),
            end_jd: ndt_to_jd(end_dt),
            parent: None,
            is_lob: current_is_lob,
            fortune_house: None,
            is_peak: false,
            is_pre_peak: false,
            is_post_peak: false,
            is_foreshadowing: false,
        });

        current_dt = end_dt;
        if current_dt >= target_end {
            break;
        }

        let next_sign = current_sign.next();
        let next_is_lob = false;

        current_sign = next_sign;
        current_is_lob = next_is_lob;
    }

    out
}

/// Generic subperiod generator (L2..L8).
///
/// Time scaling:
///   L(n) = L(n-1) / 12
///
///   L1 (Year): 360 days
///   L2 (Month): 30 days
///   L3 (Day): 2.5 days
///   L4: 5 hours
///   L5: 25 minutes
///   L6: 125 seconds
///   L7: 10.41666... seconds
///   L8: 0.868055... seconds
///
/// We use nanoseconds for precision.
///
/// Loosing of the Bond at sublevels:
///   For each parent period:
///     - Subperiods start from the parent sign and proceed in zodiacal order.
///     - The *first* time we pass through the parent sign is allowed.
///     - If the cycle would return to the parent sign a *second* time
///       while there is still time left in the parent:
///         → instead of re-entering the parent sign,
///           jump to the sign opposite the parent sign,
///           label that subperiod `is_lob = true`,
///           and continue in zodiacal order from there.
pub fn compute_subperiods(parent: &[ZRPeriod], level: u8) -> Vec<ZRPeriod> {
    let mut out = Vec::new();

    // Base L1 year in 1/9th-nanosecond ticks (`u128`):
    // 31,104,000,000,000,000 ns * 9 = 279,936,000,000,000,000 (divisible by 12^7 = 35,831,808 with 0 remainder!).
    const L1_NINTH_NS: u128 = 31_104_000_000_000_000u128 * 9;
    let divisor: u128 = match level {
        2 => 12,
        3 => 144,
        4 => 1_728,
        5 => 20_736,
        6 => 248_832,
        7 => 2_985_984,
        8 => 35_831_808,
        _ => return out,
    };
    let multiplier_ninth_ns = L1_NINTH_NS / divisor;

    for (parent_idx, p) in parent.iter().enumerate() {
        let mut current_ninth: u128 = 0;
        let p_dur_ns = (p.end - p.start).num_nanoseconds().unwrap_or(0).max(0) as u128;
        let parent_ninth_span = p_dur_ns * 9;

        // L2..L8 always *start* from the parent sign.
        let start_sign = p.sign;
        let mut sub_sign = start_sign;

        // Track how many times we’ve emitted the parent sign
        // at this level within this parent period.
        let mut times_start_sign_seen: u8 = 0;
        // Only one LoB per parent per level.
        let mut lob_done = false;

        // Index within this parent’s children (0, 1, 2, ...).
        let mut idx: u8 = 0;
        // First subperiod is never an LoB by definition.
        let mut current_is_lob = false;

        while current_ninth < parent_ninth_span {
            let years = sign_period_years(sub_sign) as u128;
            let next_ninth = (current_ninth + years * multiplier_ninth_ns).min(parent_ninth_span);

            let start_ns = (current_ninth / 9) as i64;
            let end_ns = (next_ninth / 9) as i64;
            let current_dt = p.start + Duration::nanoseconds(start_ns);
            let end_dt = if next_ninth >= parent_ninth_span {
                p.end
            } else {
                p.start + Duration::nanoseconds(end_ns)
            };

            out.push(ZRPeriod {
                level,
                index: idx,
                sign: sub_sign,
                ruler: ruler_of(sub_sign),
                start: current_dt,
                end: end_dt,
                start_jd: ndt_to_jd(current_dt),
                end_jd: ndt_to_jd(end_dt),
                parent: Some(parent_idx),
                is_lob: current_is_lob,
                fortune_house: None,
                is_peak: false,
                is_pre_peak: false,
                is_post_peak: false,
                is_foreshadowing: false,
            });

            if sub_sign == start_sign {
                times_start_sign_seen = times_start_sign_seen.saturating_add(1);
            }

            current_ninth = next_ninth;
            idx = idx.wrapping_add(1);

            if current_ninth >= parent_ninth_span {
                break;
            }

            // Prepare next sign in pure zodiac order.
            let mut next_sign = sub_sign.next();
            let mut next_is_lob = false;

            // --- Loosing of the Bond at sublevels -------------------------
            //
            // When the subperiod cycle would return to the parent sign
            // a *second* time (times_start_sign_seen >= 1, and next_sign
            // is the parent sign) and there is still time left in the parent,
            // instead of re-entering the parent sign, we jump to the
            // opposite sign and mark that new subperiod as a LoB.
            //
            // Example:
            //   Parent = Gemini:
            //     Gem, Can, Leo, Vir, Lib, Sco, Sag, Cap, Aqu, Pis, Ari, Tau,
            //     (next would be Gem again → LoB)
            //     LoB jump: Sagittarius, then zodiac order from there.
            if !lob_done && times_start_sign_seen >= 1 && next_sign == start_sign {
                next_sign = opposite_sign(start_sign);
                next_is_lob = true;
                lob_done = true;
            }
            // ----------------------------------------------------------------

            sub_sign = next_sign;
            current_is_lob = next_is_lob;
        }
    }

    out
}

/// Compute zodiacal releasing (L1–L4) for a given span, from a given Lot.
/// Pure library function; safe to call from CLI, GUI, mobile, etc.
/// NOTE: L5-L8 are NOT computed here to avoid massive memory usage and hanging.
/// They should be computed on-demand using `compute_subperiods`.
pub fn compute_zr(start: NaiveDateTime, lot_sign: Sign, span_years: f64) -> ZRResult {
    let l1 = compute_l1(start, lot_sign, span_years);
    let l2 = compute_subperiods(&l1, 2);
    let l3 = compute_subperiods(&l2, 3);
    let l4 = compute_subperiods(&l3, 4);

    // L5-L8 are left empty to be computed on demand
    let l5 = Vec::new();
    let l6 = Vec::new();
    let l7 = Vec::new();
    let l8 = Vec::new();

    ZRResult {
        l1,
        l2,
        l3,
        l4,
        l5,
        l6,
        l7,
        l8,
    }
}

/// Annotates ZR periods with Valens' Fortune-relative Peak (1/4/7/10),
/// Pre-Peak (3/6/9/12), Post-Peak (2/5/8/11), and Foreshadowing flags.
pub fn annotate_zr_fortune_flags(periods: &mut [ZRPeriod], fortune_sign: Sign) {
    let house_of = |sign: Sign| -> u8 {
        (((sign as i32 - fortune_sign as i32).rem_euclid(12)) + 1) as u8
    };
    let next_peaks_or_lob: Vec<bool> = (0..periods.len())
        .map(|i| {
            periods.get(i + 1).is_some_and(|nxt| {
                matches!(house_of(nxt.sign), 1 | 4 | 7 | 10) || nxt.is_lob
            })
        })
        .collect();
    for (i, p) in periods.iter_mut().enumerate() {
        let fh = house_of(p.sign);
        p.fortune_house = Some(fh);
        p.is_peak = matches!(fh, 1 | 4 | 7 | 10);
        p.is_pre_peak = matches!(fh, 3 | 6 | 9 | 12);
        p.is_post_peak = matches!(fh, 2 | 5 | 8 | 11);
        p.is_foreshadowing = next_peaks_or_lob[i];
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zr_l1_to_l8_u128_ninth_ns_zero_drift() {
        let start = NaiveDateTime::parse_from_str("2000-01-01 00:00:00", "%Y-%m-%d %H:%M:%S").unwrap();
        let l1 = compute_l1(start, Sign::Cancer, 30.0);
        let l2 = compute_subperiods(&l1[..1], 2);
        let l3 = compute_subperiods(&l2[..1], 3);
        let l4 = compute_subperiods(&l3[..1], 4);
        let l5 = compute_subperiods(&l4[..1], 5);
        let l6 = compute_subperiods(&l5[..1], 6);
        let l7 = compute_subperiods(&l6[..1], 7);
        let l8 = compute_subperiods(&l7[..1], 8);
        assert!(!l8.is_empty());
        assert_eq!(l8.first().unwrap().start, l7[0].start);
        assert_eq!(l8.last().unwrap().end, l7[0].end);
        let sum_l8_ns: i64 = l8.iter().map(|p| (p.end - p.start).num_nanoseconds().unwrap_or(0)).sum();
        assert_eq!(sum_l8_ns, (l7[0].end - l7[0].start).num_nanoseconds().unwrap_or(0));
    }

    #[test]
    fn batch_c_zr_valens_same_sign_shift_peak_flags_and_l8_precision() {
        // 1. annotate_zr_fortune_flags marks 1/4/7/10 Peak, 3/6/9/12 PrePeak, 2/5/8/11 PostPeak, Foreshadowing before Peak
        let start = NaiveDateTime::parse_from_str("2000-01-01 00:00:00", "%Y-%m-%d %H:%M:%S").unwrap();
        let mut l1 = compute_l1(start, Sign::Aries, 80.0);
        annotate_zr_fortune_flags(&mut l1, Sign::Aries);
        assert!(l1[0].is_peak && l1[0].fortune_house == Some(1)); // Aries
        assert!(l1[1].is_post_peak && l1[1].fortune_house == Some(2)); // Taurus
        assert!(l1[2].is_pre_peak && l1[2].is_foreshadowing && l1[2].fortune_house == Some(3)); // Gemini -> precedes Cancer Peak!
        assert!(l1[3].is_peak && l1[3].fortune_house == Some(4)); // Cancer

        // 2. Valens New Moon same-sign Spirit exception via zr_periods_for_chart (2000-02-05 13:03 UTC)
        let nm_jd = 2451580.044;
        let bodies = &crate::bodies::DEFAULT_BODY_IDS;
        let (f_l1, _) = crate::ops::zr_periods_for_chart(nm_jd, 40.7128, -74.0060, 'W' as i32, 30.0, false, bodies).unwrap();
        let (s_l1, _) = crate::ops::zr_periods_for_chart(nm_jd, 40.7128, -74.0060, 'W' as i32, 30.0, true, bodies).unwrap();
        assert_eq!(s_l1[0].sign, f_l1[0].sign.next(), "Spirit must shift +1 sign when Fortune & Spirit share the same sign");

        // 3. L7 -> L8 drill-down via ops::zr_subperiods_for_period preserves sub-second boundaries cleanly
        let l2 = compute_subperiods(&l1[..1], 2);
        let l3 = compute_subperiods(&l2[..1], 3);
        let l4 = compute_subperiods(&l3[..1], 4);
        let l5 = compute_subperiods(&l4[..1], 5);
        let l6 = compute_subperiods(&l5[..1], 6);
        let l7 = compute_subperiods(&l6[..1], 7);
        let l8_via_ops = crate::ops::zr_subperiods_for_period(l7[0].start_jd, l7[0].end_jd, &format!("{:?}", l7[0].sign), 8).unwrap();
        let l8_direct = compute_subperiods(&l7[..1], 8);
        assert_eq!(l8_via_ops.len(), l8_direct.len());
    }
}
