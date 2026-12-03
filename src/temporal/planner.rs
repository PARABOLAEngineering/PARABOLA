//! Smith's-Rule Cost-Based Lazy Predicate Pushdown Planner, Export (JSON/CSV/MD),
//! and Vault Query Persistence (`$PARABOLA_VAULT/queries/<id>.json`).

use std::path::{Path, PathBuf};

use laminar_one::bindings::{SE_MOON, SE_SIDM_LAHIRI};
use laminar_one::geom::{antiscia_deg, mod_360, shortest_separation_deg};
use serde::{Deserialize, Serialize};

use crate::analysis::compute_full_chart_analysis_with_sidereal;
use crate::dasha::{DashaSeed, DashaSystem, DashaYearBasis, compute_chart_dasha_timeline, jd_to_iso_utc};
use crate::jaimini::{CharaKarakaConfig, JaiminiConfig, JaiminiDashaConfig, compute_jaimini_report_raw};
use crate::chart_model::AspectChannel;
use crate::temporal::interval::{IntervalSet, TimeInterval};
use crate::tropical::timing::{DIURNAL_FIRDARIA, NOCTURNAL_FIRDARIA, compute_firdaria_for_year};
use crate::vedic::Graha;
use crate::vedic::ashtakavarga::{AshtakavargaConfig, compute_ashtakavarga_from_analysis, eval_kakshya_transit};
use crate::zodiac::Sign;
use crate::zr;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum TemporalPredicate {
    DashaActive {
        system: String,
        lord: String,
        level: u8,
    },
    CharaDashaActive {
        sign: usize,
    },
    ZrActive {
        lot_sign: usize,
        angular_only: bool,
        lob_only: bool,
        level: u8,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        fortune_sign: Option<usize>,
    },
    FirdariaActive {
        major_lord: String,
    },
    AnnualProfection {
        house: u8,
    },
    TransitInSign {
        body_id: i32,
        sign: usize,
    },
    TransitKakshyaBenefic {
        body_id: i32,
    },
    TransitAspect {
        body_a: i32,
        target_lon: f64,
        angle_deg: f64,
        orb_deg: f64,
        #[serde(default)]
        channel: AspectChannel,
    },
    Not {
        inner: Box<TemporalPredicate>,
    },
}

impl TemporalPredicate {
    pub fn cost_ns_per_year(&self) -> f64 {
        match self {
            Self::DashaActive { .. } | Self::CharaDashaActive { .. } | Self::FirdariaActive { .. } | Self::AnnualProfection { .. } => 40.0,
            Self::ZrActive { .. } => 60.0,
            Self::TransitInSign { .. } => 300.0,
            Self::TransitKakshyaBenefic { .. } => 600.0,
            Self::TransitAspect { .. } => 800.0,
            Self::Not { inner } => inner.cost_ns_per_year() + 20.0,
        }
    }

    pub fn estimated_selectivity(&self) -> f64 {
        match self {
            Self::DashaActive { level, .. } => match level { 1 => 0.14, 2 => 0.08, _ => 0.03 },
            Self::CharaDashaActive { .. } => 0.10,
            Self::ZrActive { angular_only, .. } => if *angular_only { 0.30 } else { 0.12 },
            Self::FirdariaActive { .. } => 0.13,
            Self::AnnualProfection { .. } => 1.0 / 12.0,
            Self::TransitInSign { .. } => 1.0 / 12.0,
            Self::TransitKakshyaBenefic { .. } => 0.45,
            Self::TransitAspect { orb_deg, .. } => (*orb_deg / 180.0).clamp(0.01, 0.25),
            Self::Not { inner } => (1.0 - inner.estimated_selectivity()).clamp(0.05, 0.99),
        }
    }

    /// Smith's Rule ratio `c / (1 - s)` — smallest executes FIRST.
    pub fn smith_score(&self) -> f64 {
        self.cost_ns_per_year() / (1.0 - self.estimated_selectivity()).max(0.01)
    }

    pub fn label(&self) -> String {
        match self {
            Self::DashaActive { system, lord, level } => format!("{system} L{level}={lord}"),
            Self::CharaDashaActive { sign } => format!("Chara sign={sign}"),
            Self::ZrActive { level, angular_only, lob_only, .. } => format!("ZR L{level} ang={angular_only} lob={lob_only}"),
            Self::FirdariaActive { major_lord } => format!("Firdaria={major_lord}"),
            Self::AnnualProfection { house } => format!("Profection H{house}"),
            Self::TransitInSign { body_id, sign } => format!("Body({body_id}) in sign {sign}"),
            Self::TransitKakshyaBenefic { body_id } => format!("Body({body_id}) Kakshya benefic"),
            Self::TransitAspect { body_a, angle_deg, orb_deg, .. } => format!("Body({body_a}) @{angle_deg:.0}°±{orb_deg:.1}°"),
            Self::Not { inner } => format!("NOT({})", inner.label()),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TemporalQuerySpec {
    pub id: String,
    pub name: String,
    pub birth_jd_ut: f64,
    pub birth_lat: f64,
    pub birth_lon: f64,
    pub sidereal_ayanamsa: Option<i32>,
    pub start_jd: f64,
    pub end_jd: f64,
    pub predicates: Vec<TemporalPredicate>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub min_duration_days: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueryExecutionTraceStep {
    pub predicate: String,
    pub smith_score: f64,
    pub input_days: f64,
    pub surviving_days: f64,
    pub surviving_intervals: usize,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TemporalQueryMatch {
    pub start_jd: f64,
    pub end_jd: f64,
    pub start_utc: String,
    pub end_utc: String,
    pub duration_days: f64,
    pub evidence: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TemporalQueryReport {
    pub query_id: String,
    pub query_name: String,
    pub trace: Vec<QueryExecutionTraceStep>,
    pub matches: Vec<TemporalQueryMatch>,
}

fn scan_spline_windows<F: Fn(f64, f64) -> bool>(
    domain: &IntervalSet<String>,
    body_id: i32,
    sidereal_aya: Option<i32>,
    step_days: f64,
    ev_label: &str,
    pred_fn: F,
) -> Result<IntervalSet<String>, String> {
    if domain.intervals.is_empty() {
        return Ok(IntervalSet::empty());
    }
    let min_s = domain.intervals.first().unwrap().start_jd;
    let max_e = domain.intervals.last().unwrap().end_jd;
    let blk = crate::temporal::spline::get_or_build_spline_checked(
        body_id,
        sidereal_aya,
        min_s,
        max_e,
    )?;
    let eval_ok = |t: f64| -> Result<bool, String> {
        let lon = match blk.eval_lon_and_speed(t) {
            Some((l, _)) => l,
            None => crate::temporal::spline::try_eval_spline_or_de441(
                body_id,
                sidereal_aya,
                t,
            )?
            .0,
        };
        Ok(pred_fn(t, lon))
    };
    let polish_boundary = |mut lo: f64, mut hi: f64, lo_ok: bool| -> Result<f64, String> {
        for _ in 0..18 {
            let mid = 0.5 * (lo + hi);
            if eval_ok(mid)? == lo_ok {
                lo = mid;
            } else {
                hi = mid;
            }
        }
        Ok(0.5 * (lo + hi))
    };
    let mut hits = Vec::new();
    for iv in &domain.intervals {
        if iv.end_jd <= iv.start_jd {
            continue;
        }
        let mut prev_t = iv.start_jd;
        let mut prev_ok = eval_ok(prev_t)?;
        let mut open_start: Option<f64> = if prev_ok { Some(prev_t) } else { None };
        while prev_t < iv.end_jd - 1e-9 {
            let cur_t = (prev_t + step_days).min(iv.end_jd);
            let cur_ok = eval_ok(cur_t)?;
            if !prev_ok && cur_ok {
                let exact_s = polish_boundary(prev_t, cur_t, false)?;
                open_start = Some(exact_s);
            } else if prev_ok && !cur_ok {
                let exact_e = polish_boundary(prev_t, cur_t, true)?;
                if let Some(os) = open_start.take() {
                    if exact_e > os {
                        hits.push(TimeInterval {
                            start_jd: os,
                            end_jd: exact_e,
                            evidence: vec![ev_label.to_string()],
                        });
                    }
                }
            }
            prev_t = cur_t;
            prev_ok = cur_ok;
        }
        if let Some(os) = open_start {
            if iv.end_jd > os {
                hits.push(TimeInterval {
                    start_jd: os,
                    end_jd: iv.end_jd,
                    evidence: vec![ev_label.to_string()],
                });
            }
        }
    }
    Ok(IntervalSet::normalize(hits))
}

fn eval_predicate(
    pred: &TemporalPredicate,
    domain: &IntervalSet<String>,
    spec: &TemporalQuerySpec,
) -> Result<IntervalSet<String>, String> {
    if domain.intervals.is_empty() {
        return Ok(IntervalSet::empty());
    }
    match pred {
        TemporalPredicate::Not { inner } => {
            let sub = eval_predicate(inner, domain, spec)?;
            Ok(domain.difference(&sub))
        }
        TemporalPredicate::DashaActive { system, lord, level } => {
            let sys = DashaSystem::parse_loose(system)?;
            let aya = spec.sidereal_ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32);
            let span_yrs = ((spec.end_jd - spec.birth_jd_ut) / 365.2422).clamp(1.0, 144.0);
            let tl = compute_chart_dasha_timeline(
                spec.birth_jd_ut, Some(spec.birth_lat), Some(spec.birth_lon), "W", sys,
                DashaYearBasis::Tropical3652422, DashaSeed::Moon, (*level).clamp(1, 3), span_yrs,
                Some(spec.birth_jd_ut), Some(aya), None,
            )?;
            let mut spans = Vec::new();
            fn collect(list: &[crate::dasha::DashaPeriod], target_lvl: u8, target_lord: &str, out: &mut Vec<TimeInterval<String>>) {
                for p in list {
                    if p.level == target_lvl && p.lord.eq_ignore_ascii_case(target_lord) {
                        out.push(TimeInterval { start_jd: p.start_jd, end_jd: p.end_jd, evidence: vec![p.path.clone()] });
                    }
                    if p.level < target_lvl {
                        collect(&p.subperiods, target_lvl, target_lord, out);
                    }
                }
            }
            collect(&tl.mahadashas, (*level).clamp(1, 3), lord, &mut spans);
            Ok(domain.intersect_same(&IntervalSet::normalize(spans)))
        }
        TemporalPredicate::CharaDashaActive { sign } => {
            let aya = spec.sidereal_ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32);
            let natal = compute_full_chart_analysis_with_sidereal(spec.birth_jd_ut, spec.birth_lat, spec.birth_lon, "W", Some(aya), None, &[])?;
            let (_, asc, lons) = crate::jaimini::extract_navagrahas(&natal)?;
            let j_rep = compute_jaimini_report_raw(spec.birth_jd_ut, asc, lons, &JaiminiConfig {
                karaka: CharaKarakaConfig::default(),
                dasha: JaiminiDashaConfig::default(),
                ..Default::default()
            });
            let spans: Vec<TimeInterval<String>> = j_rep
                .dasha_result
                .periods
                .into_iter()
                .filter(|p| p.sign == *sign % 12)
                .map(|p| TimeInterval { start_jd: p.start_jd, end_jd: p.end_jd, evidence: vec![format!("Chara {}", p.sign_name)] })
                .collect();
            Ok(domain.intersect_same(&IntervalSet::normalize(spans)))
        }
        TemporalPredicate::ZrActive { lot_sign, angular_only, lob_only, level, fortune_sign } => {
            let eff_fortune_sign: usize = fortune_sign
                .map(|s| s % 12)
                .unwrap_or_else(|| {
                    compute_full_chart_analysis_with_sidereal(
                        spec.birth_jd_ut,
                        spec.birth_lat,
                        spec.birth_lon,
                        "W",
                        spec.sidereal_ayanamsa,
                        None,
                        &[],
                    )
                    .ok()
                    .and_then(|chart| {
                        chart
                            .lots
                            .iter()
                            .find(|l| l.name == "Lot of Fortune")
                            .map(|l| (l.sign_index as usize) % 12)
                    })
                    .unwrap_or(*lot_sign % 12)
                });
            let dt = crate::ops::jd_to_utc(spec.birth_jd_ut);
            let sign = Sign::from_index(*lot_sign % 12);
            let span_yrs = ((spec.end_jd - spec.birth_jd_ut) / 360.0).clamp(1.0, 120.0);
            let res = zr::compute_zr(dt, sign, span_yrs);
            let list = match level { 1 => &res.l1, 2 => &res.l2, 3 => &res.l3, _ => &res.l4 };
            let spans: Vec<TimeInterval<String>> = list
                .iter()
                .filter(|p| {
                    (!*lob_only || p.is_lob)
                        && (!*angular_only || (((p.sign as i32 - eff_fortune_sign as i32).rem_euclid(12)) % 3 == 0))
                })
                .map(|p| TimeInterval { start_jd: p.start_jd, end_jd: p.end_jd, evidence: vec![format!("ZR L{level} {:?}", p.sign)] })
                .collect();
            Ok(domain.intersect_same(&IntervalSet::normalize(spans)))
        }
        TemporalPredicate::FirdariaActive { major_lord } => {
            let natal = compute_full_chart_analysis_with_sidereal(spec.birth_jd_ut, spec.birth_lat, spec.birth_lon, "P", None, None, &[])?;
            let sched = if natal.is_day_chart { &DIURNAL_FIRDARIA } else { &NOCTURNAL_FIRDARIA };
            let mut spans = Vec::new();
            for age in 0..110u32 {
                let fy = compute_firdaria_for_year(age, sched);
                if fy.major.eq_ignore_ascii_case(major_lord) {
                    spans.push(TimeInterval {
                        start_jd: spec.birth_jd_ut + age as f64 * 365.242199,
                        end_jd: spec.birth_jd_ut + (age + 1) as f64 * 365.242199,
                        evidence: vec![fy.short_label],
                    });
                }
            }
            Ok(domain.intersect_same(&IntervalSet::normalize(spans)))
        }
        TemporalPredicate::AnnualProfection { house } => {
            let h_target = (*house).clamp(1, 12);
            let mut spans = Vec::new();
            for age in 0..110u32 {
                if ((age % 12) as u8 + 1) == h_target {
                    spans.push(TimeInterval {
                        start_jd: spec.birth_jd_ut + age as f64 * 365.242199,
                        end_jd: spec.birth_jd_ut + (age + 1) as f64 * 365.242199,
                        evidence: vec![format!("Age {age} H{h_target} Profection")],
                    });
                }
            }
            Ok(domain.intersect_same(&IntervalSet::normalize(spans)))
        }
        TemporalPredicate::TransitInSign { body_id, sign } => {
            let target_s = *sign % 12;
            let step = if *body_id == SE_MOON as i32 { 0.125 } else { 1.0 };
            scan_spline_windows(domain, *body_id, spec.sidereal_ayanamsa, step, &pred.label(), |_, lon| {
                ((mod_360(lon) / 30.0).floor() as usize) % 12 == target_s
            })
        }
        TemporalPredicate::TransitKakshyaBenefic { body_id } => {
            let aya = spec.sidereal_ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32);
            let natal = compute_full_chart_analysis_with_sidereal(spec.birth_jd_ut, spec.birth_lat, spec.birth_lon, "W", Some(aya), None, &[])?;
            let av = compute_ashtakavarga_from_analysis(&natal, &AshtakavargaConfig::default())?;
            let graha = Graha::from_preset_id(*body_id).unwrap_or(Graha::Saturn);
            let step = if *body_id == SE_MOON as i32 { 0.125 } else { 0.5 };
            scan_spline_windows(domain, *body_id, Some(aya), step, &pred.label(), |_, lon| {
                eval_kakshya_transit(&av, graha, lon).benefic_in_kakshya
            })
        }
        TemporalPredicate::TransitAspect { body_a, target_lon, angle_deg, orb_deg, channel } => {
            let eff_target = match channel {
                AspectChannel::Zodiacal => *target_lon,
                AspectChannel::Antiscia => antiscia_deg(*target_lon),
                AspectChannel::ContraAntiscia => laminar_one::geom::contra_antiscia_deg(*target_lon),
            };
            let step = if *body_a == SE_MOON as i32 { 0.08 } else { 0.5 };
            scan_spline_windows(domain, *body_a, spec.sidereal_ayanamsa, step, &pred.label(), |_, lon| {
                (shortest_separation_deg(lon, eff_target) - *angle_deg).abs() <= *orb_deg
            })
        }
    }
}

pub fn run_temporal_query(spec: &TemporalQuerySpec) -> Result<TemporalQueryReport, String> {
    if spec.end_jd <= spec.start_jd {
        return Err("Query end_jd must exceed start_jd".into());
    }
    let mut ordered: Vec<&TemporalPredicate> = spec.predicates.iter().collect();
    ordered.sort_by(|a, b| a.smith_score().partial_cmp(&b.smith_score()).unwrap_or(std::cmp::Ordering::Equal));

    let mut current = IntervalSet::from_single(spec.start_jd, spec.end_jd, None);
    let mut trace = Vec::with_capacity(ordered.len());

    for pred in ordered {
        let in_days = current.total_days();
        current = eval_predicate(pred, &current, spec)?;
        trace.push(QueryExecutionTraceStep {
            predicate: pred.label(),
            smith_score: pred.smith_score(),
            input_days: in_days,
            surviving_days: current.total_days(),
            surviving_intervals: current.intervals.len(),
        });
        if current.intervals.is_empty() {
            break;
        }
    }

    if let Some(min_d) = spec.min_duration_days {
        current = current.min_duration_filter(min_d);
    }

    let matches = current
        .intervals
        .into_iter()
        .map(|iv| TemporalQueryMatch {
            start_jd: iv.start_jd,
            end_jd: iv.end_jd,
            start_utc: jd_to_iso_utc(iv.start_jd),
            end_utc: jd_to_iso_utc(iv.end_jd),
            duration_days: iv.end_jd - iv.start_jd,
            evidence: iv.evidence,
        })
        .collect();

    Ok(TemporalQueryReport { query_id: spec.id.clone(), query_name: spec.name.clone(), trace, matches })
}

pub fn export_query_results_csv(rep: &TemporalQueryReport) -> String {
    let mut out = String::from("start_jd,end_jd,start_utc,end_utc,duration_days,evidence\n");
    for m in &rep.matches {
        out.push_str(&format!("{:.6},{:.6},{},{},{:.4},\"{}\"\n", m.start_jd, m.end_jd, m.start_utc, m.end_utc, m.duration_days, m.evidence.join("; ")));
    }
    out
}

pub fn export_query_results_markdown(rep: &TemporalQueryReport) -> String {
    let mut out = format!("# Temporal Query: {} ({})\n\n| Start UTC | End UTC | Days | Evidence |\n|---|---|---:|---|\n", rep.query_name, rep.query_id);
    for m in &rep.matches {
        out.push_str(&format!("| {} | {} | {:.2} | {} |\n", m.start_utc, m.end_utc, m.duration_days, m.evidence.join(", ")));
    }
    out
}

fn queries_dir_in(vault_root: &Path) -> PathBuf {
    vault_root.join("queries")
}

pub fn save_temporal_query_in_dir(vault_root: &Path, spec: &TemporalQuerySpec) -> Result<PathBuf, String> {
    let safe_id: String = spec.id.chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-').collect();
    if safe_id.is_empty() { return Err("Query ID must contain alphanumeric characters".into()); }
    let dir = queries_dir_in(vault_root);
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let p = dir.join(format!("{safe_id}.json"));
    let json = serde_json::to_string_pretty(spec).map_err(|e| e.to_string())?;
    std::fs::write(&p, json).map_err(|e| e.to_string())?;
    Ok(p)
}

pub fn list_temporal_queries_in_dir(vault_root: &Path) -> Vec<TemporalQuerySpec> {
    let dir = queries_dir_in(vault_root);
    let Ok(rd) = std::fs::read_dir(&dir) else { return Vec::new(); };
    let mut list = Vec::new();
    for entry in rd.flatten() {
        let p = entry.path();
        if p.extension().is_some_and(|e| e == "json") {
            if let Ok(raw) = std::fs::read_to_string(&p) {
                if let Ok(q) = serde_json::from_str::<TemporalQuerySpec>(&raw) {
                    list.push(q);
                }
            }
        }
    }
    list.sort_by(|a, b| a.id.cmp(&b.id));
    list
}

pub fn delete_temporal_query_in_dir(vault_root: &Path, query_id: &str) -> Result<bool, String> {
    let safe_id: String = query_id.chars().filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-').collect();
    let p = queries_dir_in(vault_root).join(format!("{safe_id}.json"));
    if p.exists() {
        std::fs::remove_file(&p).map_err(|e| e.to_string())?;
        Ok(true)
    } else {
        Ok(false)
    }
}

pub fn save_temporal_query(spec: &TemporalQuerySpec) -> Result<PathBuf, String> {
    save_temporal_query_in_dir(&crate::ui_theme::resolve_vault_root_dir(), spec)
}

pub fn list_temporal_queries() -> Vec<TemporalQuerySpec> {
    list_temporal_queries_in_dir(&crate::ui_theme::resolve_vault_root_dir())
}

pub fn delete_temporal_query(query_id: &str) -> Result<bool, String> {
    delete_temporal_query_in_dir(&crate::ui_theme::resolve_vault_root_dir(), query_id)
}

#[cfg(test)]
mod tests {
    use super::*;
    use laminar_one::bindings::{SE_JUPITER, SE_SATURN};

    #[test]
    fn smith_rule_query_a_jyotish_and_query_b_tropical_execute_and_persist() {
        let j2k = 2451545.0;
        let query_a = TemporalQuerySpec {
            id: "bench_jyotish_a".into(),
            name: "Jyotish 5-Condition Pushdown".into(),
            birth_jd_ut: j2k - 3650.0,
            birth_lat: 28.6139,
            birth_lon: 77.2090,
            sidereal_ayanamsa: Some(1),
            start_jd: j2k,
            end_jd: j2k + 3652.5,
            predicates: vec![
                TemporalPredicate::TransitKakshyaBenefic { body_id: SE_SATURN as i32 },
                TemporalPredicate::TransitInSign { body_id: SE_JUPITER as i32, sign: 8 },
                TemporalPredicate::DashaActive { system: "vimshottari".into(), lord: "Jupiter".into(), level: 1 },
            ],
            min_duration_days: Some(0.5),
        };
        let rep_a = run_temporal_query(&query_a).unwrap();
        // Verify Smith's Rule ran Dasha BEFORE TransitInSign/Kakshya
        assert!(rep_a.trace[0].predicate.starts_with("vimshottari"));
        let csv = export_query_results_csv(&rep_a);
        assert!(csv.starts_with("start_jd,end_jd"));

        let query_b = TemporalQuerySpec {
            id: "bench_tropical_b".into(),
            name: "Tropical Profection + ZR + Firdaria".into(),
            birth_jd_ut: j2k - 2000.0,
            birth_lat: 51.5,
            birth_lon: -0.1,
            sidereal_ayanamsa: None,
            start_jd: j2k,
            end_jd: j2k + 3652.5,
            predicates: vec![
                TemporalPredicate::AnnualProfection { house: 10 },
                TemporalPredicate::ZrActive { lot_sign: 0, angular_only: true, lob_only: false, level: 2, fortune_sign: None },
            ],
            min_duration_days: None,
        };
        let rep_b = run_temporal_query(&query_b).unwrap();
        assert!(!rep_b.trace.is_empty());

        // Vault query CRUD persistence
        let tmp = std::env::temp_dir().join("parabola_query_vault_test");
        let _ = std::fs::remove_dir_all(&tmp);
        save_temporal_query_in_dir(&tmp, &query_a).unwrap();
        assert_eq!(list_temporal_queries_in_dir(&tmp).len(), 1);
        assert!(delete_temporal_query_in_dir(&tmp, "bench_jyotish_a").unwrap());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn planner_zr_uses_fortune_angularity_out_of_range_errors_and_polishes() {
        let j2k = 2451545.0;
        // 1. ZR Spirit angularity checks against fortune_sign (5 = Virgo), NOT lot_sign (0 = Aries).
        let q_zr = TemporalQuerySpec {
            id: "zr_fortune_ref".into(),
            name: "ZR Fortune Reference".into(),
            birth_jd_ut: j2k - 3000.0,
            birth_lat: 40.7128,
            birth_lon: -74.0060,
            sidereal_ayanamsa: None,
            start_jd: j2k - 3000.0,
            end_jd: j2k + 12000.0,
            predicates: vec![TemporalPredicate::ZrActive {
                lot_sign: 0,
                angular_only: true,
                lob_only: false,
                level: 1,
                fortune_sign: Some(5), // Virgo -> angles are 5, 8, 11, 2 (reaches Gemini L1 after 23y)
            }],
            min_duration_days: None,
        };
        let rep = run_temporal_query(&q_zr).unwrap();
        assert!(!rep.matches.is_empty());
        // Aries (0), Cancer (3), Libra (6), Capricorn (9) are cadent/succedent wrt Virgo (5)
        for m in &rep.matches {
            let ev = m.evidence.join(" ");
            assert!(
                !ev.contains("Aries") && !ev.contains("Cancer") && !ev.contains("Libra") && !ev.contains("Capricorn"),
                "Unexpected non-Fortune-angular sign in evidence: {ev}"
            );
        }

        // 2. Out-of-range ephemeris returns Err cleanly (never panics or returns false 0° Aries).
        let oob = TemporalQuerySpec {
            id: "oob_range".into(),
            name: "Out of ephemeris bounds".into(),
            birth_jd_ut: j2k,
            birth_lat: 0.0,
            birth_lon: 0.0,
            sidereal_ayanamsa: None,
            start_jd: -5000000.0,
            end_jd: -4999900.0,
            predicates: vec![TemporalPredicate::TransitInSign {
                body_id: SE_MOON as i32,
                sign: 0,
            }],
            min_duration_days: None,
        };
        assert!(run_temporal_query(&oob).is_err());

        // 3. Sun sign ingress polishing achieves sub-hour precision around Aries ingress ~2000-03-20 07:35 UTC.
        let ingress_q = TemporalQuerySpec {
            id: "sun_aries_polish".into(),
            name: "Sun Aries Ingress Polish".into(),
            birth_jd_ut: j2k,
            birth_lat: 0.0,
            birth_lon: 0.0,
            sidereal_ayanamsa: None,
            start_jd: 2451622.0,
            end_jd: 2451626.0,
            predicates: vec![TemporalPredicate::TransitInSign {
                body_id: laminar_one::bindings::SE_SUN as i32,
                sign: 0,
            }],
            min_duration_days: None,
        };
        let ing_rep = run_temporal_query(&ingress_q).unwrap();
        assert_eq!(ing_rep.matches.len(), 1);
        let expected_jd = unsafe { laminar_one::bindings::swe_julday(2000, 3, 20, 7.588, 1) };
        assert!(
            (ing_rep.matches[0].start_jd - expected_jd).abs() < 0.02,
            "Polished ingress start_jd={} vs expected={}",
            ing_rep.matches[0].start_jd,
            expected_jd
        );
    }
}
