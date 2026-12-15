//! Tropical Research Suite: Complete Essential/Accidental Dignities, Reception,
//! Master of the Nativity (Almuten Figuris, Oikodespotes, Kurios), Antiscia & Contra-Antiscia,
//! Firdaria, Profections, Distributions through Bounds, Primary Directions,
//! Returns, Composite/Davison, Harmonics, Relocation, Local Space, & Progressions,
//! plus Planetary Hours, Horary Judgment, Decumbiture, Mundane Cycles, and the
//! Electional search/alert scorer.

pub mod antiscia;
pub mod charts;
pub mod decumbiture;
pub mod dignity;
pub mod electional;
pub mod extra_techniques;
pub mod horary;
pub mod master;
pub mod mundane;
pub mod planetary_hours;
pub mod timing;

pub use antiscia::{
    AntisciaContact, AntisciaOrbProfile, AntisciaReport, bodily_antiscion_deg,
    compute_antiscia_report,
};
pub use charts::{
    CompositeMethod, HarmonicSpectrumReport, LocalSpaceRay, PlanetReturnReport,
    RelocationOrLocalSpaceReport, ReturnChartReport, ReturnKind, Uranian90DialReport,
    Uranian90Entry, Uranian90MidpointHit, compute_composite_chart, compute_davison_chart,
    compute_harmonic_spectrum, compute_local_space_rays, compute_planet_return,
    compute_progressed_lunations, compute_relocation_chart,
    compute_secondary_progression_chart, compute_progression_chart, progressed_jd, ProgressedAngles, ProgressionRate,
    compute_solar_arc_chart, compute_solar_or_lunar_return,
    compute_solar_or_lunar_return_with_options, compute_uranian_90_dial,
    compute_uranian_90_dial_rich,
};
pub use dignity::{
    BoundsProfile, DispositorGraph, EssentialDignityProfile, SectAlignment,
    SolarProximityState, TriplicityProfile, TropicalDignityConfig, TropicalDignityReport,
    bounds_ruler, evaluate_tropical_dignity, triplicity_lords,
};
pub use decumbiture::{
    CrisisDay, DecumbitureConfig, DecumbitureReport, compute_decumbiture,
};
pub use electional::{
    ELECTION_DISCLAIMER, ElectionCandidate, ElectionCategory, ElectionConfig,
    ElectionScoreComponent, ElectionSearchReport, search_elections,
};
pub use horary::{
    HoraryConfig, HoraryContact, HoraryJudgment, HorarySignificator, judge_horary,
};
pub use mundane::{
    AriesIngress, GrandConjunction, MundaneReport, compute_aries_ingresses,
    compute_grand_conjunctions, compute_mundane_report,
};
pub use planetary_hours::{
    CHALDEAN_ORDER, PLANETARY_DAY_RULERS, PlanetaryHour, PlanetaryHoursReport,
    compute_planetary_hours, planetary_hour_at, ruler_for_planetary_hour,
};
pub use master::{
    AlmutenHouseMode, AlmutenPlanetRow, AlmutenVariant, DisqualificationRecord,
    HellenisticMasterMethod, HylegicalPlaceScore, KuriosCandidate, LuminaryMasterPolicy,
    MasterLens, MasterOfNativityConfig, MasterOfNativityReport, MasterPlanet, PrenatalSyzygyInfo,
    SyzygyFullMoonRule, evaluate_master_of_nativity, evaluate_master_raw,
    evaluate_master_raw_full, evaluate_master_raw_with_outers,
};
pub use timing::{
    DirectionKey, DistributionsReport, FirdariaSystem, FirdariaYear, PROFECTION_HOUSES,
    PrimaryDirectionHit, PrimaryDirectionsReport, ProfectionSummary, compute_distributions_through_bounds,
    compute_firdaria_at_elapsed, compute_firdaria_for_year, compute_primary_directions,
    compute_profections_summary,
};
