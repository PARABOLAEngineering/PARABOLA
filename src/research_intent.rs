//! Single extensible Research Command / Result router for PARABOLA Observatory engines.
//!
//! All Phases 2–7 analytical capabilities route through `Command::Research` /
//! `CommandResult::Research` in `crate::intent` without expanding the 14-export C ABI.

use laminar_one::bindings::{SE_MOON, SE_SIDM_LAHIRI, SE_SUN};
use serde::{Deserialize, Serialize};

use crate::analysis::{FullChartAnalysis, compute_full_chart_analysis_with_sidereal};
use crate::dasha::{
    KalachakraConfig, KalachakraResult, compute_kalachakra_dasha, render_varga_chart_report_text,
};
use crate::feature_registry::{
    FeatureCatalogEntry, PinnedFeatureEvaluation, UniversalSearchHit, evaluate_pinned_features,
    list_feature_catalog, search_universal,
};
use crate::jaimini::{JaiminiConfig, JaiminiReport, compute_jaimini_from_analysis};
use crate::kp::{KpReport, compute_kp_report};
use crate::lots::{
    GulikaMandiProfile, JyotishSpecialPointsReport, VarnadaConvention,
    compute_jyotish_special_points,
};
use crate::panchanga::{
    MuhurtaActivity, MuhurtaCandidate, PanchangaConfig, PanchangaReport, compute_panchanga_report,
    search_muhurta_windows,
};
use crate::tajika::{TajikaConfig, VarshaphalaReport, compute_varshaphala};
use crate::temporal::{
    TemporalQueryReport, TemporalQuerySpec, export_query_results_csv,
    export_query_results_markdown, run_temporal_query,
};
use crate::temporal_vault::{delete_temporal_query, list_temporal_queries, save_temporal_query};
use crate::tropical::antiscia::{AntisciaOrbProfile, AntisciaReport, compute_antiscia_report};
use crate::tropical::charts::{
    CompositeChartReport, HarmonicSpectrumReport, PlanetReturnReport, ProgressedLunationEvent,
    RelocationOrLocalSpaceReport, ReturnChartReport, ReturnKind, Uranian90Entry,
    compute_composite_chart, compute_davison_chart, compute_harmonic_spectrum,
    compute_local_space_rays, compute_planet_return, compute_progressed_lunations,
    compute_progression_chart, compute_solar_arc_chart, compute_solar_or_lunar_return,
    compute_uranian_90_dial, ProgressedAngles, ProgressionRate,
};
use crate::tropical::extra_techniques::{ExtraTechniquesReport, compute_extra_techniques};
use crate::tropical::decumbiture::{
    DecumbitureConfig, DecumbitureReport, compute_decumbiture,
};
use crate::tropical::electional::{
    ElectionConfig, ElectionSearchReport, search_elections,
};
use crate::tropical::horary::{HoraryConfig, HoraryJudgment, judge_horary};
use crate::tropical::mundane::{MundaneReport, compute_mundane_report};
use crate::tropical::planetary_hours::{PlanetaryHoursReport, compute_planetary_hours};
use crate::election_store::{
    ElectionAlert, delete_election_alert, due_election_alerts, list_election_alerts,
    upsert_election_alert,
};
use crate::tropical::dignity::{
    BoundsProfile, TropicalDignityConfig, TropicalDignityReport, evaluate_tropical_dignity,
};
use crate::tropical::master::{
    MasterOfNativityConfig, MasterOfNativityReport, evaluate_master_of_nativity,
};
use crate::tropical::timing::{
    DirectionKey, DistributionsReport, FirdariaSystem, PrimaryDirectionsReport, ProfectionSummary,
    compute_distributions_through_bounds, compute_primary_directions, compute_profections_summary,
};
use crate::ui_theme::PinnedFeatureRef;
use crate::vedic::Graha;
use crate::vedic::ashtakavarga::{
    AshtakavargaConfig, AshtakavargaReport, KakshyaTransitEval, compute_ashtakavarga_from_analysis,
    eval_kakshya_transit,
};
use crate::vedic::nakshatra_adv::{
    AshtakootaReport, ChandraBalaEval, NakshatraAdvInfo, TaraBalaEval, analyze_nakshatra_adv,
    compute_ashtakoota, eval_chandra_bala, eval_tara_bala,
};
use crate::vedic::shadbala::{ShadbalaConfig, ShadbalaSuiteReport, compute_shadbala_from_analysis};
use crate::vedic::varga::{
    VargaConventions, VargaDivision, VargaSensitivityReport, VargaSuiteReport,
    compute_birth_time_sensitivity, compute_varga_suite,
};
use crate::vedic::yogas::{YogasReport, evaluate_yogas_from_analysis};

crate::define_serde_defaults! {
    default_hsys_w: String = "W".to_string();
    default_hsys_p: String = "P".to_string();
    default_lahiri_opt: Option<i32> = Some(SE_SIDM_LAHIRI as i32);
    default_square_style: String = "north".to_string();
    default_label_style: String = "vedic_abbr".to_string();
    default_max_harmonic_12: u16 = 12;
    default_span_100: f64 = 100.0;
    default_max_age_80: f64 = 80.0;
    default_true_flag: bool = true;
    default_seventh: u8 = 7;
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum ResearchCommand {
    Ping,
    VargaSuite {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_w")]
        hsys: String,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        divisions: Vec<VargaDivision>,
        #[serde(default)]
        conventions: VargaConventions,
    },
    VargaSensitivity {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_w")]
        hsys: String,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        divisions: Vec<VargaDivision>,
        #[serde(default)]
        conventions: VargaConventions,
        #[serde(default)]
        offsets_seconds: Vec<i64>,
    },
    VargaSquareText {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_w")]
        hsys: String,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        division: VargaDivision,
        #[serde(default)]
        conventions: VargaConventions,
        #[serde(default = "default_square_style")]
        style: String,
        #[serde(default = "default_label_style")]
        label_style: String,
    },
    Shadbala {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        config: ShadbalaConfig,
    },
    JyotishSpecialPoints {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        varnada_convention: VarnadaConvention,
        #[serde(default)]
        gulika_mandi_profile: GulikaMandiProfile,
    },
    Sudarshana {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
    },
    Ashtakavarga {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        config: AshtakavargaConfig,
        #[serde(default)]
        transit_body_id: Option<i32>,
        #[serde(default)]
        transit_lon_deg: Option<f64>,
    },
    Yogas {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
    },
    Jaimini {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        config: JaiminiConfig,
    },
    KalachakraDasha {
        birth_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_lahiri_opt")]
        ayanamsa: Option<i32>,
        #[serde(default)]
        moon_sidereal_lon: Option<f64>,
        #[serde(default)]
        config: KalachakraConfig,
    },
    NakshatraAdv {
        natal_moon_lon_sid: f64,
        #[serde(default)]
        transit_moon_lon_sid: Option<f64>,
        #[serde(default)]
        other_transit_signs: Vec<usize>,
    },
    Ashtakoota {
        moon_a_lon_sid: f64,
        moon_b_lon_sid: f64,
    },
    Panchanga {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default)]
        config: PanchangaConfig,
    },
    MuhurtaSearch {
        start_jd: f64,
        end_jd: f64,
        lat: f64,
        lon: f64,
        activity: MuhurtaActivity,
        #[serde(default)]
        natal_moon_lon_sid: Option<f64>,
        #[serde(default)]
        config: PanchangaConfig,
    },
    Varshaphala {
        birth_jd_ut: f64,
        birth_lat: f64,
        birth_lon: f64,
        #[serde(default)]
        config: TajikaConfig,
    },
    KpChart {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default)]
        horary_number: Option<u16>,
        #[serde(default)]
        ayanamsa_id: Option<i32>,
    },
    TropicalDignity {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        config: TropicalDignityConfig,
    },
    MasterOfNativity {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        config: MasterOfNativityConfig,
    },
    Antiscia {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        profile: AntisciaOrbProfile,
        #[serde(default)]
        custom_orb: Option<f64>,
    },
    Profections {
        birth_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_w")]
        hsys: String,
        target_jd: f64,
        #[serde(default)]
        firdaria_system: FirdariaSystem,
    },
    Distributions {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_w")]
        hsys: String,
        #[serde(default)]
        bounds_profile: BoundsProfile,
        #[serde(default)]
        key: DirectionKey,
        #[serde(default = "default_span_100")]
        span_years: f64,
    },
    PrimaryDirections {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        key: DirectionKey,
        #[serde(default = "default_max_age_80")]
        max_age_years: f64,
    },
    SolarOrLunarReturn {
        birth_jd_ut: f64,
        after_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default)]
        kind: ReturnKind,
    },
    HarmonicSpectrum {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default = "default_max_harmonic_12")]
        max_n: u16,
    },
    CompositeChart {
        a_jd_ut: f64,
        a_lat: f64,
        a_lon: f64,
        b_jd_ut: f64,
        b_lat: f64,
        b_lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
    },
    DavisonChart {
        a_jd_ut: f64,
        a_lat: f64,
        a_lon: f64,
        b_jd_ut: f64,
        b_lat: f64,
        b_lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
    },
    LocalSpace {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
    },
    ProgressedLunations {
        birth_jd_ut: f64,
        #[serde(default = "default_span_100")]
        span_years: f64,
    },
    Uranian90Dial {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
    },
    SecondaryProgression {
        birth_jd_ut: f64,
        target_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
        #[serde(default)]
        rate: ProgressionRate,
        #[serde(default)]
        angles: ProgressedAngles,
    },
    /// Valens decennials, lord of the orb and Gauquelin sectors.
    ExtraTechniques {
        birth_jd_ut: f64,
        target_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
    },
    SolarArcDirections {
        birth_jd_ut: f64,
        target_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
    },
    PlanetaryReturn {
        birth_jd_ut: f64,
        after_jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        body_id: i32,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
    },
    HoraryJudgment {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default = "default_seventh")]
        quesited_house: u8,
        #[serde(default = "default_true_flag")]
        include_minor_aspects: bool,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
    },
    PlanetaryHours {
        jd_ut: f64,
        lat: f64,
        lon: f64,
    },
    Decumbiture {
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default = "default_hsys_p")]
        hsys: String,
        #[serde(default)]
        config: DecumbitureConfig,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
    },
    ElectionalSearch {
        config: ElectionConfig,
    },
    MundaneReport {
        start_jd_ut: f64,
        end_jd_ut: f64,
    },
    SetElectionAlert {
        alert: ElectionAlert,
    },
    ListElectionAlerts,
    DeleteElectionAlert {
        id: String,
    },
    DueElectionAlerts {
        now_jd_ut: f64,
    },
    RunTemporalQuery {
        spec: TemporalQuerySpec,
    },
    SaveTemporalQuery {
        spec: TemporalQuerySpec,
    },
    ListTemporalQueries,
    DeleteTemporalQuery {
        query_id: String,
    },
    ExportTemporalQuery {
        report: TemporalQueryReport,
        format: String,
    },
    GetFeatureCatalog {
        #[serde(default)]
        tradition: Option<String>,
        #[serde(default)]
        exposure_level: Option<String>,
    },
    SearchUniversal {
        query: String,
        #[serde(default)]
        category_filter: Option<String>,
        #[serde(default = "default_true_flag")]
        include_kb: bool,
        #[serde(default)]
        include_cases: bool,
        #[serde(default = "default_true_flag")]
        include_saved_queries: bool,
    },
    EvaluatePinnedFeatures {
        pins: Vec<PinnedFeatureRef>,
        jd_ut: f64,
        lat: f64,
        lon: f64,
        #[serde(default)]
        sidereal_ayanamsa: Option<i32>,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum ResearchResult {
    Pong { subsystem: String },
    VargaSuite { report: VargaSuiteReport },
    VargaSensitivity { report: VargaSensitivityReport },
    VargaSquareText { text: String, division: VargaDivision },
    Shadbala { report: ShadbalaSuiteReport },
    JyotishSpecialPoints { report: JyotishSpecialPointsReport },
    Sudarshana { report: crate::vedic::sudarshana::SudarshanaReport },
    Ashtakavarga {
        report: AshtakavargaReport,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        kakshya_transit: Option<KakshyaTransitEval>,
    },
    Yogas { report: YogasReport },
    Jaimini { report: JaiminiReport },
    KalachakraDasha { report: KalachakraResult },
    NakshatraAdv {
        natal: NakshatraAdvInfo,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        transit: Option<NakshatraAdvInfo>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        tara_bala: Option<TaraBalaEval>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        chandra_bala: Option<ChandraBalaEval>,
    },
    Ashtakoota { report: AshtakootaReport },
    Panchanga { report: PanchangaReport },
    MuhurtaSearch { candidates: Vec<MuhurtaCandidate> },
    Varshaphala { report: VarshaphalaReport },
    KpChart { report: KpReport },
    TropicalDignity { report: TropicalDignityReport },
    MasterOfNativity { report: MasterOfNativityReport },
    Antiscia { report: AntisciaReport },
    Profections { summary: ProfectionSummary },
    Distributions { report: DistributionsReport },
    PrimaryDirections { report: PrimaryDirectionsReport },
    SolarOrLunarReturn { report: ReturnChartReport },
    HarmonicSpectrum { report: HarmonicSpectrumReport },
    CompositeChart { report: CompositeChartReport },
    DavisonChart { report: CompositeChartReport },
    LocalSpace { report: RelocationOrLocalSpaceReport },
    ProgressedLunations { events: Vec<ProgressedLunationEvent> },
    Uranian90Dial { entries: Vec<Uranian90Entry> },
    SecondaryProgression { chart: FullChartAnalysis },
    ExtraTechniques { report: ExtraTechniquesReport },
    SolarArcDirections { chart: FullChartAnalysis },
    PlanetaryReturn { report: PlanetReturnReport },
    HoraryJudgment { report: HoraryJudgment },
    PlanetaryHours { report: PlanetaryHoursReport },
    Decumbiture { report: DecumbitureReport },
    ElectionalSearch { report: ElectionSearchReport },
    MundaneReport { report: MundaneReport },
    ElectionAlerts { alerts: Vec<ElectionAlert> },
    ElectionAlertDeleted { deleted: bool },
    TemporalQueryResult { report: TemporalQueryReport },
    TemporalQuerySaved { path: String },
    TemporalQueryList { queries: Vec<TemporalQuerySpec> },
    TemporalQueryDeleted { deleted: bool },
    TemporalQueryExported { format: String, content: String },
    FeatureCatalog { entries: Vec<FeatureCatalogEntry> },
    UniversalSearchHits { hits: Vec<UniversalSearchHit> },
    PinnedFeaturesEvaluated { items: Vec<PinnedFeatureEvaluation> },
}

fn chart_with_ayanamsa(
    jd_ut: f64,
    lat: f64,
    lon: f64,
    hsys: &str,
    aya: Option<i32>,
) -> Result<FullChartAnalysis, String> {
    let mut ids = crate::bodies::DEFAULT_BODY_IDS.to_vec();
    ids.push(laminar_one::bindings::SE_TRUE_NODE as i32);
    ids.push(crate::bodies::SOUTH_NODE_ID);
    compute_full_chart_analysis_with_sidereal(jd_ut, lat, lon, hsys, aya, None, &ids)
}

fn exposure_rank(level: &str) -> u8 {
    match level.trim().to_ascii_lowercase().as_str() {
        "standard" => 0,
        "advanced" => 1,
        _ => 2,
    }
}

pub fn dispatch_research_command(cmd: &ResearchCommand) -> Result<ResearchResult, String> {
    match cmd {
        ResearchCommand::Ping => Ok(ResearchResult::Pong {
            subsystem: "observatory_research_v1".to_string(),
        }),
        ResearchCommand::VargaSuite { jd_ut, lat, lon, hsys, ayanamsa, divisions, conventions } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, aya)?;
            Ok(ResearchResult::VargaSuite {
                report: compute_varga_suite(&analysis, divisions, conventions),
            })
        }
        ResearchCommand::VargaSensitivity { jd_ut, lat, lon, hsys, ayanamsa, divisions, conventions, offsets_seconds } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, aya)?;
            Ok(ResearchResult::VargaSensitivity {
                report: compute_birth_time_sensitivity(&analysis, divisions, conventions, offsets_seconds),
            })
        }
        ResearchCommand::VargaSquareText { jd_ut, lat, lon, hsys, ayanamsa, division, conventions, style, label_style } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, aya)?;
            let suite = compute_varga_suite(&analysis, &[*division], conventions);
            let rep = suite.charts.first().ok_or("Missing computed varga chart")?;
            let text = render_varga_chart_report_text(rep, style, label_style, &analysis.utc_datetime, &analysis.zodiac_mode);
            Ok(ResearchResult::VargaSquareText { text, division: *division })
        }
        ResearchCommand::Shadbala { jd_ut, lat, lon, ayanamsa, config } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, "W", aya)?;
            Ok(ResearchResult::Shadbala {
                report: compute_shadbala_from_analysis(&analysis, config)?,
            })
        }
        ResearchCommand::JyotishSpecialPoints { jd_ut, lat, lon, ayanamsa, varnada_convention, gulika_mandi_profile } => {
            let aya = ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32);
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, "W", Some(aya))?;
            let sun = analysis.planets.iter().find(|p| p.id == SE_SUN as i32).ok_or("Missing Sun")?.lon;
            let moon = analysis.planets.iter().find(|p| p.id == SE_MOON as i32).ok_or("Missing Moon")?.lon;
            Ok(ResearchResult::JyotishSpecialPoints {
                report: compute_jyotish_special_points(
                    *jd_ut,
                    *lat,
                    *lon,
                    aya,
                    sun,
                    moon,
                    analysis.asc,
                    *varnada_convention,
                    *gulika_mandi_profile,
                ),
            })
        }
        ResearchCommand::Ashtakavarga { jd_ut, lat, lon, ayanamsa, config, transit_body_id, transit_lon_deg } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, "W", aya)?;
            let report = compute_ashtakavarga_from_analysis(&analysis, config)?;
            let kakshya_transit = transit_body_id.and_then(|bid| {
                let g = Graha::ALL.into_iter().find(|g| g.body_id() == bid)?;
                let tlon = transit_lon_deg.or_else(|| analysis.planets.iter().find(|p| p.id == bid).map(|p| p.lon))?;
                Some(eval_kakshya_transit(&report, g, tlon))
            });
            Ok(ResearchResult::Ashtakavarga { report, kakshya_transit })
        }
        ResearchCommand::Yogas { jd_ut, lat, lon, ayanamsa } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, "W", aya)?;
            Ok(ResearchResult::Yogas {
                report: evaluate_yogas_from_analysis(&analysis)?,
            })
        }
        ResearchCommand::Sudarshana { jd_ut, lat, lon, ayanamsa } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, "W", aya)?;
            let mut lons = [f64::NAN; 7];
            for g in Graha::ALL {
                let p = analysis
                    .planets
                    .iter()
                    .find(|p| p.id == g.body_id())
                    .ok_or_else(|| format!("{} absent from chart", g.name()))?;
                lons[g.idx()] = p.lon;
            }
            let rahu = analysis
                .planets
                .iter()
                .find(|p| p.id == laminar_one::bindings::SE_TRUE_NODE as i32)
                .map(|p| p.lon);
            Ok(ResearchResult::Sudarshana {
                report: crate::vedic::sudarshana::compute_sudarshana(&lons, analysis.asc, rahu),
            })
        }
        ResearchCommand::Jaimini { jd_ut, lat, lon, ayanamsa, config } => {
            let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, "W", aya)?;
            Ok(ResearchResult::Jaimini {
                report: compute_jaimini_from_analysis(&analysis, config)?,
            })
        }
        ResearchCommand::KalachakraDasha { birth_jd_ut, lat, lon, ayanamsa, moon_sidereal_lon, config } => {
            let mlon = match moon_sidereal_lon {
                Some(v) => *v,
                None => {
                    let aya = Some(ayanamsa.unwrap_or(SE_SIDM_LAHIRI as i32));
                    let analysis = chart_with_ayanamsa(*birth_jd_ut, *lat, *lon, "W", aya)?;
                    analysis.planets.iter().find(|p| p.id == SE_MOON as i32).ok_or("Missing Moon")?.lon
                }
            };
            Ok(ResearchResult::KalachakraDasha {
                report: compute_kalachakra_dasha(*birth_jd_ut, mlon, config),
            })
        }
        ResearchCommand::NakshatraAdv { natal_moon_lon_sid, transit_moon_lon_sid, other_transit_signs } => {
            let natal = analyze_nakshatra_adv(*natal_moon_lon_sid);
            let (transit, tara_bala, chandra_bala) = if let Some(tlon) = transit_moon_lon_sid {
                let tr = analyze_nakshatra_adv(*tlon);
                let tb = eval_tara_bala(natal.index, tr.index);
                let n_sign = ((natal_moon_lon_sid.rem_euclid(360.0) / 30.0).floor() as usize) % 12;
                let t_sign = ((tlon.rem_euclid(360.0) / 30.0).floor() as usize) % 12;
                let cb = eval_chandra_bala(n_sign, t_sign, other_transit_signs);
                (Some(tr), Some(tb), Some(cb))
            } else {
                (None, None, None)
            };
            Ok(ResearchResult::NakshatraAdv { natal, transit, tara_bala, chandra_bala })
        }
        ResearchCommand::Ashtakoota { moon_a_lon_sid, moon_b_lon_sid } => {
            Ok(ResearchResult::Ashtakoota {
                report: compute_ashtakoota(*moon_a_lon_sid, *moon_b_lon_sid),
            })
        }
        ResearchCommand::Panchanga { jd_ut, lat, lon, config } => {
            Ok(ResearchResult::Panchanga {
                report: compute_panchanga_report(*jd_ut, *lat, *lon, config)?,
            })
        }
        ResearchCommand::MuhurtaSearch { start_jd, end_jd, lat, lon, activity, natal_moon_lon_sid, config } => {
            Ok(ResearchResult::MuhurtaSearch {
                candidates: search_muhurta_windows(*start_jd, *end_jd, *lat, *lon, *activity, *natal_moon_lon_sid, config)?,
            })
        }
        ResearchCommand::Varshaphala { birth_jd_ut, birth_lat, birth_lon, config } => {
            Ok(ResearchResult::Varshaphala {
                report: compute_varshaphala(*birth_jd_ut, *birth_lat, *birth_lon, config)?,
            })
        }
        ResearchCommand::KpChart { jd_ut, lat, lon, horary_number, ayanamsa_id } => {
            Ok(ResearchResult::KpChart {
                report: compute_kp_report(*jd_ut, *lat, *lon, *horary_number, *ayanamsa_id)?,
            })
        }
        ResearchCommand::TropicalDignity { jd_ut, lat, lon, hsys, config } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::TropicalDignity {
                report: evaluate_tropical_dignity(&analysis, config)?,
            })
        }
        ResearchCommand::MasterOfNativity { jd_ut, lat, lon, hsys, config } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::MasterOfNativity {
                report: evaluate_master_of_nativity(&analysis, config)?,
            })
        }
        ResearchCommand::Antiscia { jd_ut, lat, lon, hsys, sidereal_ayanamsa, profile, custom_orb } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, *sidereal_ayanamsa)?;
            Ok(ResearchResult::Antiscia {
                report: compute_antiscia_report(&analysis, *profile, *custom_orb),
            })
        }
        ResearchCommand::Profections { birth_jd_ut, lat, lon, hsys, target_jd, firdaria_system } => {
            let analysis = chart_with_ayanamsa(*birth_jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::Profections {
                summary: compute_profections_summary(&analysis, *target_jd, *firdaria_system),
            })
        }
        ResearchCommand::Distributions { jd_ut, lat, lon, hsys, bounds_profile, key, span_years } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::Distributions {
                report: compute_distributions_through_bounds(&analysis, *bounds_profile, *key, *span_years),
            })
        }
        ResearchCommand::PrimaryDirections { jd_ut, lat, lon, hsys, key, max_age_years } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::PrimaryDirections {
                report: compute_primary_directions(&analysis, *key, *max_age_years),
            })
        }
        ResearchCommand::SolarOrLunarReturn { birth_jd_ut, after_jd_ut, lat, lon, kind } => {
            Ok(ResearchResult::SolarOrLunarReturn {
                report: compute_solar_or_lunar_return(*birth_jd_ut, *after_jd_ut, *lat, *lon, *kind)?,
            })
        }
        ResearchCommand::HarmonicSpectrum { jd_ut, lat, lon, hsys, max_n } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::HarmonicSpectrum {
                report: compute_harmonic_spectrum(&analysis, *max_n),
            })
        }
        ResearchCommand::CompositeChart { a_jd_ut, a_lat, a_lon, b_jd_ut, b_lat, b_lon, hsys } => {
            let a = chart_with_ayanamsa(*a_jd_ut, *a_lat, *a_lon, hsys, None)?;
            let b = chart_with_ayanamsa(*b_jd_ut, *b_lat, *b_lon, hsys, None)?;
            Ok(ResearchResult::CompositeChart {
                report: compute_composite_chart(&a, &b, hsys),
            })
        }
        ResearchCommand::DavisonChart { a_jd_ut, a_lat, a_lon, b_jd_ut, b_lat, b_lon, hsys } => {
            let a = chart_with_ayanamsa(*a_jd_ut, *a_lat, *a_lon, hsys, None)?;
            let b = chart_with_ayanamsa(*b_jd_ut, *b_lat, *b_lon, hsys, None)?;
            Ok(ResearchResult::DavisonChart {
                report: compute_davison_chart(&a, &b, hsys)?,
            })
        }
        ResearchCommand::LocalSpace { jd_ut, lat, lon, hsys } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::LocalSpace {
                report: compute_local_space_rays(&analysis),
            })
        }
        ResearchCommand::ProgressedLunations { birth_jd_ut, span_years } => {
            Ok(ResearchResult::ProgressedLunations {
                events: compute_progressed_lunations(*birth_jd_ut, *span_years),
            })
        }
        ResearchCommand::Uranian90Dial { jd_ut, lat, lon, hsys } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::Uranian90Dial {
                entries: compute_uranian_90_dial(&analysis),
            })
        }
        ResearchCommand::SecondaryProgression {
            birth_jd_ut,
            target_jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
            rate,
            angles,
        } => {
            let chart = compute_progression_chart(
                *birth_jd_ut,
                *target_jd_ut,
                *lat,
                *lon,
                hsys,
                *sidereal_ayanamsa,
                None,
                *rate,
                *angles,
            )?;
            Ok(ResearchResult::SecondaryProgression { chart })
        }
        ResearchCommand::ExtraTechniques { birth_jd_ut, target_jd_ut, lat, lon, hsys } => {
            let analysis = chart_with_ayanamsa(*birth_jd_ut, *lat, *lon, hsys, None)?;
            Ok(ResearchResult::ExtraTechniques { report: compute_extra_techniques(&analysis, *target_jd_ut) })
        }
        ResearchCommand::SolarArcDirections {
            birth_jd_ut,
            target_jd_ut,
            lat,
            lon,
            hsys,
            sidereal_ayanamsa,
        } => {
            let natal = chart_with_ayanamsa(*birth_jd_ut, *lat, *lon, hsys, *sidereal_ayanamsa)?;
            let chart = compute_solar_arc_chart(
                &natal,
                *target_jd_ut,
                *sidereal_ayanamsa,
                None,
            )?;
            Ok(ResearchResult::SolarArcDirections { chart })
        }
        ResearchCommand::PlanetaryReturn {
            birth_jd_ut,
            after_jd_ut,
            lat,
            lon,
            hsys,
            body_id,
            sidereal_ayanamsa,
        } => Ok(ResearchResult::PlanetaryReturn {
            report: compute_planet_return(
                *birth_jd_ut,
                *after_jd_ut,
                *lat,
                *lon,
                hsys,
                *body_id,
                *sidereal_ayanamsa,
                None,
            )?,
        }),
        ResearchCommand::HoraryJudgment {
            jd_ut,
            lat,
            lon,
            hsys,
            quesited_house,
            include_minor_aspects,
            sidereal_ayanamsa,
        } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, *sidereal_ayanamsa)?;
            Ok(ResearchResult::HoraryJudgment {
                report: judge_horary(
                    &analysis,
                    &HoraryConfig {
                        quesited_house: *quesited_house,
                        include_minor_aspects: *include_minor_aspects,
                        ..Default::default()
                    },
                )?,
            })
        }
        ResearchCommand::PlanetaryHours { jd_ut, lat, lon } => {
            Ok(ResearchResult::PlanetaryHours {
                report: compute_planetary_hours(*jd_ut, *lat, *lon)?,
            })
        }
        ResearchCommand::Decumbiture {
            jd_ut,
            lat,
            lon,
            hsys,
            config,
            sidereal_ayanamsa,
        } => {
            let analysis = chart_with_ayanamsa(*jd_ut, *lat, *lon, hsys, *sidereal_ayanamsa)?;
            Ok(ResearchResult::Decumbiture {
                report: compute_decumbiture(&analysis, config)?,
            })
        }
        ResearchCommand::ElectionalSearch { config } => Ok(ResearchResult::ElectionalSearch {
            report: search_elections(config)?,
        }),
        ResearchCommand::MundaneReport {
            start_jd_ut,
            end_jd_ut,
        } => Ok(ResearchResult::MundaneReport {
            report: compute_mundane_report(*start_jd_ut, *end_jd_ut)?,
        }),
        ResearchCommand::SetElectionAlert { alert } => {
            let root = crate::ui_theme::resolve_vault_root_dir();
            Ok(ResearchResult::ElectionAlerts {
                alerts: upsert_election_alert(&root, alert.clone())?,
            })
        }
        ResearchCommand::ListElectionAlerts => {
            let root = crate::ui_theme::resolve_vault_root_dir();
            Ok(ResearchResult::ElectionAlerts {
                alerts: list_election_alerts(&root),
            })
        }
        ResearchCommand::DeleteElectionAlert { id } => {
            let root = crate::ui_theme::resolve_vault_root_dir();
            Ok(ResearchResult::ElectionAlertDeleted {
                deleted: delete_election_alert(&root, id)?,
            })
        }
        ResearchCommand::DueElectionAlerts { now_jd_ut } => {
            let root = crate::ui_theme::resolve_vault_root_dir();
            Ok(ResearchResult::ElectionAlerts {
                alerts: due_election_alerts(&root, *now_jd_ut),
            })
        }
        ResearchCommand::RunTemporalQuery { spec } => {
            Ok(ResearchResult::TemporalQueryResult {
                report: run_temporal_query(spec)?,
            })
        }
        ResearchCommand::SaveTemporalQuery { spec } => {
            let path = save_temporal_query(spec)?;
            Ok(ResearchResult::TemporalQuerySaved {
                path: path.display().to_string(),
            })
        }
        ResearchCommand::ListTemporalQueries => {
            Ok(ResearchResult::TemporalQueryList {
                queries: list_temporal_queries(),
            })
        }
        ResearchCommand::DeleteTemporalQuery { query_id } => {
            Ok(ResearchResult::TemporalQueryDeleted {
                deleted: delete_temporal_query(query_id)?,
            })
        }
        ResearchCommand::ExportTemporalQuery { report, format } => {
            let fmt = format.trim().to_ascii_lowercase();
            let content = match fmt.as_str() {
                "csv" => export_query_results_csv(report),
                "md" | "markdown" => export_query_results_markdown(report),
                _ => return Err(format!("Unsupported temporal export format '{format}'")),
            };
            Ok(ResearchResult::TemporalQueryExported { format: fmt, content })
        }
        ResearchCommand::GetFeatureCatalog { tradition, exposure_level } => {
            let max_rank = exposure_level.as_deref().map(exposure_rank);
            let mut entries = list_feature_catalog();
            entries.retain(|e| {
                let trad_ok = tradition
                    .as_deref()
                    .filter(|t| !t.trim().is_empty() && !t.eq_ignore_ascii_case("all"))
                    .map(|t| e.tradition.eq_ignore_ascii_case(t) || e.tradition == "both")
                    .unwrap_or(true);
                let exp_ok = max_rank.map(|r| exposure_rank(&e.min_exposure) <= r).unwrap_or(true);
                trad_ok && exp_ok
            });
            Ok(ResearchResult::FeatureCatalog { entries })
        }
        ResearchCommand::SearchUniversal { query, category_filter, include_kb, include_cases, include_saved_queries } => {
            Ok(ResearchResult::UniversalSearchHits {
                hits: search_universal(
                    query,
                    category_filter.as_deref(),
                    *include_kb,
                    *include_cases,
                    *include_saved_queries,
                ),
            })
        }
        ResearchCommand::EvaluatePinnedFeatures { pins, jd_ut, lat, lon, sidereal_ayanamsa } => {
            Ok(ResearchResult::PinnedFeaturesEvaluated {
                items: evaluate_pinned_features(pins, *jd_ut, *lat, *lon, *sidereal_ayanamsa),
            })
        }
    }
}
