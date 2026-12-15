//! CLI subcommands for PARABOLA Observatory Engines:
//! `jyotish`, `jaimini`, `panchanga`, `muhurta`, `tajika`, `kp`, `tropical`, `master`, `query`, `find`.
//! Every subcommand routes cleanly through the Aphelion Intent Bus (`Command::Research`).

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err, print_json_or};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::election_store::ElectionAlert;
use crate::panchanga::{MuhurtaActivity, PanchangaConfig};
use crate::research_intent::{ResearchCommand, ResearchResult};
use crate::tajika::TajikaConfig;
use crate::temporal::{TemporalPredicate, TemporalQuerySpec};
use crate::tropical::antiscia::AntisciaOrbProfile;
use crate::tropical::charts::{ProgressedAngles, ReturnKind};
use crate::tropical::dignity::{BoundsProfile, TropicalDignityConfig};
use crate::tropical::electional::{ElectionCategory, ElectionConfig};
use crate::tropical::master::{MasterLens, MasterOfNativityConfig};
use crate::tropical::timing::{DirectionKey, FirdariaSystem};
use crate::vedic::varga::{D150Convention, VargaConventions, VargaDivision};
use crate::zodiac::SIGN_NAMES;

fn run_research(
    cmd: ResearchCommand,
    json: bool,
    on_result: impl FnOnce(&ResearchResult),
) -> RecoveryResult<()> {
    match dispatch_intent_traced(&Command::Research(Box::new(cmd))) {
        CommandResult::Research(res) => {
            let r = *res;
            print_json_or(json, &r, on_result);
            RecoveryResult::Success(())
        }
        CommandResult::Error { reason } => cli_err(reason),
        other => cli_err(format!("Expected CommandResult::Research, got {other:?}")),
    }
}

fn parse_divisions(raw: Option<&str>) -> Result<Vec<VargaDivision>, String> {
    let Some(s) = raw.filter(|x| !x.trim().is_empty()) else {
        return Ok(Vec::new());
    };
    let t = s.trim();
    if t.eq_ignore_ascii_case("all") || t.eq_ignore_ascii_case("all22") {
        return Ok(VargaDivision::ALL_22.to_vec());
    }
    t.split(',').map(VargaDivision::from_code).collect()
}

fn parse_activity(raw: &str) -> Result<MuhurtaActivity, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "travel" => Ok(MuhurtaActivity::Travel),
        "marriage" | "vivaha" => Ok(MuhurtaActivity::Marriage),
        "house_entry" | "house" | "griha_pravesha" => Ok(MuhurtaActivity::HouseEntry),
        "business" | "commerce" | "vyapara" => Ok(MuhurtaActivity::Business),
        "learning" | "vidyarambha" => Ok(MuhurtaActivity::Learning),
        "medical" | "ausadha" => Ok(MuhurtaActivity::Medical),
        "general" | "all" => Ok(MuhurtaActivity::GeneralAuspicious),
        other => Err(format!("Unsupported Muhurta activity '{other}'")),
    }
}

fn parse_election_category(raw: &str) -> Result<ElectionCategory, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "marriage" => Ok(ElectionCategory::Marriage),
        "business" => Ok(ElectionCategory::Business),
        "travel" => Ok(ElectionCategory::Travel),
        "surgery" => Ok(ElectionCategory::Surgery),
        "legal" => Ok(ElectionCategory::Legal),
        "real_estate" | "realestate" | "property" => Ok(ElectionCategory::RealEstate),
        "home_purchase" | "home" | "house" => Ok(ElectionCategory::HomePurchase),
        "childbirth" | "birth" => Ok(ElectionCategory::Childbirth),
        "general" | "all" => Ok(ElectionCategory::General),
        other => Err(format!("Unsupported election category '{other}'")),
    }
}

fn parse_direction_key(raw: &str) -> Result<DirectionKey, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "naibod" => Ok(DirectionKey::Naibod),
        "ptolemy" => Ok(DirectionKey::PtolemyOneDeg),
        "solar_arc" | "true_solar" => Ok(DirectionKey::TrueSolarArcRa),
        "converse_naibod" => Ok(DirectionKey::ConverseNaibod),
        other => Err(format!(
            "Unsupported direction key '{other}' (expected naibod|ptolemy|solar_arc|converse_naibod)"
        )),
    }
}

fn parse_bounds(raw: &str) -> Result<BoundsProfile, String> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "egyptian" => Ok(BoundsProfile::Egyptian),
        "lilly" | "lilly_ptolemaic" => Ok(BoundsProfile::LillyPtolemaic),
        "critical" | "critical_greek" => Ok(BoundsProfile::CriticalGreekPtolemaic),
        other => Err(format!("Unsupported bounds profile '{other}'")),
    }
}

// ── 1. JYOTISH ───────────────────────────────────────────────────────────────

#[derive(Args, Debug, Clone)]
pub struct JyotishArgs {
    #[command(subcommand)]
    pub action: JyotishSubcommand,
}

#[derive(Args, Debug, Clone, Default)]
pub struct VargaConvCliOpts {
    /// D2 convention (parashara|parivrittidvaya|kashinatha|somanatha|jagannatha)
    #[arg(long)] pub d2_conv: Option<String>,
    /// D3 convention (parashara|jagannatha|somanatha|parivrittitraya)
    #[arg(long)] pub d3_conv: Option<String>,
    /// D24 convention (parashara_forward|parashara_reverse_even)
    #[arg(long)] pub d24_conv: Option<String>,
    /// D30 convention (parashara_unequal|parivritti_equal)
    #[arg(long)] pub d30_conv: Option<String>,
    /// D60 convention (parashara_from_sign|from_aries_cyclic)
    #[arg(long)] pub d60_conv: Option<String>,
    /// D108 convention (d9_of_d12|d12_of_d9|cyclic_aries)
    #[arg(long)] pub d108_conv: Option<String>,
    /// D150 convention (equal150|unequal_shodashavarga150)
    #[arg(long)] pub d150_conv: Option<String>,
}

fn parse_conv_opt<T: serde::de::DeserializeOwned>(
    raw: &Option<String>,
    val: &str,
) -> Result<Option<T>, String> {
    raw.as_deref()
        .map(|s| {
            serde_json::from_str(&format!("\"{}\"", s.trim().to_ascii_lowercase()))
                .map_err(|_| format!("Invalid {val} convention '{s}'"))
        })
        .transpose()
}

impl VargaConvCliOpts {
    fn to_conventions(&self, unequal_150: bool) -> Result<VargaConventions, String> {
        let mut c = VargaConventions::default();
        if let Some(v) = parse_conv_opt(&self.d2_conv, "D2")? { c.d2 = v; }
        if let Some(v) = parse_conv_opt(&self.d3_conv, "D3")? { c.d3 = v; }
        if let Some(v) = parse_conv_opt(&self.d24_conv, "D24")? { c.d24 = v; }
        if let Some(v) = parse_conv_opt(&self.d30_conv, "D30")? { c.d30 = v; }
        if let Some(v) = parse_conv_opt(&self.d60_conv, "D60")? { c.d60 = v; }
        if let Some(v) = parse_conv_opt(&self.d108_conv, "D108")? { c.d108 = v; }
        if let Some(v) = parse_conv_opt(&self.d150_conv, "D150")? {
            c.d150 = v;
        } else if unequal_150 {
            c.d150 = D150Convention::UnequalShodashavarga150;
        }
        Ok(c)
    }
}

#[derive(Subcommand, Debug, Clone)]
pub enum JyotishSubcommand {
    /// Shodashavarga D1-D60, D81, D108, D150 & optional ±Δt sensitivity
    Varga {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value = "W")] hsys: String,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        /// Comma-separated divisions (e.g. D1,D9,D10,D60,D150) or `all` for all 22
        #[arg(long)] divisions: Option<String>,
        /// Use Unequal Shodashavarga 150 Nadiamsa partition
        #[arg(long)] unequal_150: bool,
        /// Also evaluate ±Δt birth-time sensitivity
        #[arg(long)] sensitivity: bool,
        #[command(flatten)] conv: VargaConvCliOpts,
        #[arg(long)] json: bool,
    },
    /// Render a Varga D-chart as North/South Indian ASCII square art
    Square {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value = "D9")] division: String,
        #[arg(long, default_value = "north")] style: String,
        #[arg(long, default_value = "vedic_abbr")] labels: String,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[command(flatten)] conv: VargaConvCliOpts,
        #[arg(long)] json: bool,
    },
    /// Six-fold Shadbala Virupas & Bhava Bala
    Shadbala {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[arg(long)] json: bool,
    },
    /// Ashtakavarga 7-BAV, SAV (337), Shodhya Pinda & Kakshya
    Ashtakavarga {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[arg(long)] json: bool,
    },
    /// Classical Yogas with Shadbala & Neecha Bhanga qualification
    Yogas {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[arg(long)] json: bool,
    },
    /// Special Lagnas, Aprakasha & Gulika/Mandi Upagrahas
    Specials {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[arg(long)] json: bool,
    },
    /// Sudarshana Chakra: Lagna, Chandra and Surya three-frame overlay
    Sudarshana {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[arg(long)] json: bool,
    },
    /// Kalachakra Dasha (Savya/Apasavya, Deha & Jeeva Rashi)
    Kalachakra {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 1)] ayanamsa: i32,
        #[arg(long)] moon_lon: Option<f64>,
        #[arg(long)] json: bool,
    },
    /// Nakshatra (27+Abhijit), Tara Bala & Chandra Bala
    Nakshatra {
        #[arg(long)] natal_moon_lon: f64,
        #[arg(long)] transit_moon_lon: Option<f64>,
        #[arg(long)] json: bool,
    },
    /// 36-point Ashtakoota Lunar Synastry
    Ashtakoota {
        #[arg(long)] moon_a_lon: f64,
        #[arg(long)] moon_b_lon: f64,
        #[arg(long)] json: bool,
    },
}

pub fn handle_jyotish_cli(args: JyotishArgs) -> RecoveryResult<()> {
    match args.action {
        JyotishSubcommand::Varga { jd, lat, lon, hsys, ayanamsa, divisions, unequal_150, sensitivity, conv: conv_opts, json } => {
            let divs = match parse_divisions(divisions.as_deref()) {
                Ok(d) => d,
                Err(e) => return cli_err(e),
            };
            let conv = match conv_opts.to_conventions(unequal_150) {
                Ok(c) => c,
                Err(e) => return cli_err(e),
            };
            if sensitivity {
                run_research(
                    ResearchCommand::VargaSensitivity { jd_ut: jd, lat, lon, hsys, ayanamsa: Some(ayanamsa), divisions: divs, conventions: conv, offsets_seconds: Vec::new() },
                    json,
                    |res| {
                        if let ResearchResult::VargaSensitivity { report } = res {
                            println!("Varga ±Δt sensitivity: {} boundary flips detected", report.flips.len());
                        }
                    },
                )
            } else {
                run_research(
                    ResearchCommand::VargaSuite { jd_ut: jd, lat, lon, hsys, ayanamsa: Some(ayanamsa), divisions: divs, conventions: conv },
                    json,
                    |res| {
                        if let ResearchResult::VargaSuite { report } = res {
                            println!("=== Shodashavarga Suite (Ayanamsa {:.4}°) ===", report.ayanamsa_deg);
                            for ch in &report.charts {
                                println!("  {} -> Asc {} ({:.2}°)", ch.title, ch.asc_sign_name, ch.asc_deg_in_sign);
                            }
                            if !report.vargottama_bodies.is_empty() {
                                println!("  Vargottama: {}", report.vargottama_bodies.join(", "));
                            }
                        }
                    },
                )
            }
        }
        JyotishSubcommand::Square { jd, lat, lon, division, style, labels, ayanamsa, conv: conv_opts, json } => {
            let div = match VargaDivision::from_code(&division) {
                Ok(d) => d,
                Err(e) => return cli_err(e),
            };
            let conv = match conv_opts.to_conventions(false) {
                Ok(c) => c,
                Err(e) => return cli_err(e),
            };
            run_research(
                ResearchCommand::VargaSquareText { jd_ut: jd, lat, lon, hsys: "W".into(), ayanamsa: Some(ayanamsa), division: div, conventions: conv, style, label_style: labels },
                json,
                |res| {
                    if let ResearchResult::VargaSquareText { text, .. } = res {
                        println!("{text}");
                    }
                },
            )
        }
        JyotishSubcommand::Shadbala { jd, lat, lon, ayanamsa, json } => run_research(
            ResearchCommand::Shadbala { jd_ut: jd, lat, lon, ayanamsa: Some(ayanamsa), config: Default::default() },
            json,
            |res| {
                if let ResearchResult::Shadbala { report } = res {
                    println!("=== Shadbala (Strongest: {} | Weakest: {}) ===", report.strongest_graha, report.weakest_graha);
                    for g in &report.grahas {
                        println!("  {:8} Sthana {:6.1} Dig {:5.1} Uchcha {:5.1}", g.graha, g.sthana_bala, g.dig_bala, g.uchcha_bala);
                    }
                }
            },
        ),
        JyotishSubcommand::Ashtakavarga { jd, lat, lon, ayanamsa, json } => run_research(
            ResearchCommand::Ashtakavarga { jd_ut: jd, lat, lon, ayanamsa: Some(ayanamsa), config: Default::default(), transit_body_id: None, transit_lon_deg: None },
            json,
            |res| {
                if let ResearchResult::Ashtakavarga { report, .. } = res {
                    println!("=== Ashtakavarga SAV Total = {} (Lagna {}) ===", report.sav_total, SIGN_NAMES[report.asc_sign]);
                    println!("  SAV [Ar..Pi]: {:?}", report.sav_points);
                }
            },
        ),
        JyotishSubcommand::Yogas { jd, lat, lon, ayanamsa, json } => run_research(
            ResearchCommand::Yogas { jd_ut: jd, lat, lon, ayanamsa: Some(ayanamsa) },
            json,
            |res| {
                if let ResearchResult::Yogas { report } = res {
                    println!("=== Classical Yogas ({} active / {} evaluated) ===", report.active_count, report.yogas.len());
                    for y in &report.yogas {
                        println!("  [{}] {:?} — {}", y.name, y.status, y.rationale);
                    }
                }
            },
        ),
        JyotishSubcommand::Specials { jd, lat, lon, ayanamsa, json } => run_research(
            ResearchCommand::JyotishSpecialPoints { jd_ut: jd, lat, lon, ayanamsa: Some(ayanamsa), varnada_convention: Default::default(), gulika_mandi_profile: Default::default() },
            json,
            |res| {
                if let ResearchResult::JyotishSpecialPoints { report } = res {
                    println!("=== Jyotish Special Points (JD {:.5}) ===", report.jd_ut);
                    for pt in &report.special_lagnas.points {
                        println!("  {:18}: {:?} ({})", pt.name, pt.sign_name, pt.rule_summary);
                    }
                }
            },
        ),
        JyotishSubcommand::Sudarshana { jd, lat, lon, ayanamsa, json } => run_research(
            ResearchCommand::Sudarshana { jd_ut: jd, lat, lon, ayanamsa: Some(ayanamsa) },
            json,
            |res| {
                if let ResearchResult::Sudarshana { report } = res {
                    println!(
                        "=== Sudarshana Chakra (Lagna {}, Moon {}, Sun {}) ===",
                        report.lagna_sign, report.chandra_sign, report.surya_sign
                    );
                    for b in &report.bodies {
                        println!(
                            "  {:8} {:10} L{:2} C{:2} S{:2} — {}",
                            b.name,
                            b.sign_name,
                            b.lagna_house,
                            b.chandra_house,
                            b.surya_house,
                            b.composite
                        );
                    }
                }
            },
        ),
        JyotishSubcommand::Kalachakra { jd, lat, lon, ayanamsa, moon_lon, json } => run_research(
            ResearchCommand::KalachakraDasha { birth_jd_ut: jd, lat, lon, ayanamsa: Some(ayanamsa), moon_sidereal_lon: moon_lon, config: Default::default() },
            json,
            |res| {
                if let ResearchResult::KalachakraDasha { report } = res {
                    println!("=== Kalachakra ({} Pada {}, {}) Paramayus {}y ===", report.nakshatra_name, report.pada, report.group, report.paramayus);
                    println!("  Deha: {} | Jeeva: {} | {} periods", report.deha_sign, report.jeeva_sign, report.periods.len());
                }
            },
        ),
        JyotishSubcommand::Nakshatra { natal_moon_lon, transit_moon_lon, json } => run_research(
            ResearchCommand::NakshatraAdv { natal_moon_lon_sid: natal_moon_lon, transit_moon_lon_sid: transit_moon_lon, other_transit_signs: Vec::new() },
            json,
            |res| {
                if let ResearchResult::NakshatraAdv { natal, tara_bala, .. } = res {
                    println!("Natal: {} P{} (Dasha lord: {}, Abhijit: {})", natal.name, natal.pada, natal.dasha_lord, natal.in_abhijit_intercalary);
                    let g = &natal.gandanta;
                    if g.in_gandanta {
                        println!(
                            "Gandanta: {} / {} — {} side, {:.2}° from the knot{}{}",
                            g.rashi_junction,
                            g.nakshatra_junction,
                            g.side,
                            g.distance_deg,
                            if g.abhukta_mula { " [Abhukta Mula]" } else { "" },
                            if g.ganda_moola { " [Ganda Moola]" } else { "" },
                        );
                    } else if g.ganda_moola {
                        println!("Ganda Moola nakshatra (outside the junction orb)");
                    }
                    if let Some(tb) = tara_bala {
                        println!("Tara Bala: {} (#{}) favorable={}", tb.tara_name, tb.tara_number, tb.favorable);
                    }
                }
            },
        ),
        JyotishSubcommand::Ashtakoota { moon_a_lon, moon_b_lon, json } => run_research(
            ResearchCommand::Ashtakoota { moon_a_lon_sid: moon_a_lon, moon_b_lon_sid: moon_b_lon },
            json,
            |res| {
                if let ResearchResult::Ashtakoota { report } = res {
                    println!("Ashtakoota: {}/{} ({} <-> {}) | Nadi dosha={} (cancelled={})", report.total_points, report.max_points, report.moon_a_nak, report.moon_b_nak, report.nadi_dosha, report.nadi_cancelled);
                }
            },
        ),
    }
}

// ── 2–6. JAIMINI, PANCHANGA, MUHURTA, TAJIKA, KP ──────────────────────────────

#[derive(Args, Debug, Clone)]
pub struct JaiminiArgs {
    #[arg(long)] pub jd: f64,
    #[arg(long)] pub lat: f64,
    #[arg(long)] pub lon: f64,
    #[arg(long, default_value_t = 1)] pub ayanamsa: i32,
    #[arg(long)] pub json: bool,
}

pub fn handle_jaimini_cli(a: JaiminiArgs) -> RecoveryResult<()> {
    run_research(
        ResearchCommand::Jaimini { jd_ut: a.jd, lat: a.lat, lon: a.lon, ayanamsa: Some(a.ayanamsa), config: Default::default() },
        a.json,
        |res| {
            if let ResearchResult::Jaimini { report } = res {
                println!("=== Jaimini Observatory (AL={} UL={}) ===", SIGN_NAMES[report.arudha_report.al_sign], SIGN_NAMES[report.arudha_report.ul_sign]);
                for k in &report.karakas {
                    println!("  {:4} -> {:?} in {} ({:.2}°)", k.role, k.graha, k.sign_name, k.raw_deg_in_sign);
                }
            }
        },
    )
}

#[derive(Args, Debug, Clone)]
pub struct PanchangaArgs {
    #[arg(long)] pub jd: f64,
    #[arg(long)] pub lat: f64,
    #[arg(long)] pub lon: f64,
    #[arg(long)] pub ayanamsa: Option<i32>,
    #[arg(long)] pub json: bool,
}

pub fn handle_panchanga_cli(a: PanchangaArgs) -> RecoveryResult<()> {
    let config = PanchangaConfig { ayanamsa_id: a.ayanamsa, ..Default::default() };
    run_research(
        ResearchCommand::Panchanga { jd_ut: a.jd, lat: a.lat, lon: a.lon, config },
        a.json,
        |res| {
            if let ResearchResult::Panchanga { report } = res {
                println!("=== Panchanga ({}) ===", report.amanta_month);
                println!("  Tithi: {} (#{}) | Vara: {} ({})", report.tithi_name, report.tithi_number, report.vara_name, report.vara_ruler);
                println!("  Nakshatra: {} P{} | Yoga: {} | Karana: {}", report.nakshatra_name, report.nakshatra_pada, report.yoga_name, report.karana_name);
                println!("  Hora: {} | Choghadiya: {}", report.hora_lord, report.choghadiya);
            }
        },
    )
}

#[derive(Args, Debug, Clone)]
pub struct MuhurtaArgs {
    #[arg(long)] pub start_jd: f64,
    #[arg(long)] pub end_jd: f64,
    #[arg(long)] pub lat: f64,
    #[arg(long)] pub lon: f64,
    #[arg(long, default_value = "general")] pub activity: String,
    #[arg(long)] pub natal_moon_lon: Option<f64>,
    #[arg(long)] pub json: bool,
}

pub fn handle_muhurta_cli(a: MuhurtaArgs) -> RecoveryResult<()> {
    let act = match parse_activity(&a.activity) {
        Ok(v) => v,
        Err(e) => return cli_err(e),
    };
    run_research(
        ResearchCommand::MuhurtaSearch { start_jd: a.start_jd, end_jd: a.end_jd, lat: a.lat, lon: a.lon, activity: act, natal_moon_lon_sid: a.natal_moon_lon, config: Default::default() },
        a.json,
        |res| {
            if let ResearchResult::MuhurtaSearch { candidates } = res {
                println!("Muhurta candidates found: {}", candidates.len());
                for c in candidates.iter().take(15) {
                    println!("  {} score={} approved={} [{}]", c.utc_iso, c.score, c.approved, c.reasons.join("; "));
                }
            }
        },
    )
}

#[derive(Args, Debug, Clone)]
pub struct TajikaArgs {
    #[arg(long)] pub birth_jd: f64,
    #[arg(long)] pub lat: f64,
    #[arg(long)] pub lon: f64,
    #[arg(long, default_value_t = 0)] pub year_offset: u16,
    #[arg(long)] pub ayanamsa: Option<i32>,
    #[arg(long)] pub json: bool,
}

pub fn handle_tajika_cli(a: TajikaArgs) -> RecoveryResult<()> {
    let config = TajikaConfig { varsha_year_offset: a.year_offset, ayanamsa_id: a.ayanamsa, ..Default::default() };
    run_research(
        ResearchCommand::Varshaphala { birth_jd_ut: a.birth_jd, birth_lat: a.lat, birth_lon: a.lon, config },
        a.json,
        |res| {
            if let ResearchResult::Varshaphala { report } = res {
                println!("=== Tajika Varshaphala (Year +{}) ===", report.varsha_year_offset);
                println!("  Return: {} | Varshesha: {:?} | Muntha: {} (H{})", report.return_utc, report.varshesha, report.muntha_sign_name, report.muntha_house_in_varsha);
                println!("  Tajika Yogas: {} | Mudda spans: {}", report.tajika_yogas.len(), report.mudda_dasha.len());
            }
        },
    )
}

#[derive(Args, Debug, Clone)]
pub struct KpArgs {
    #[arg(long)] pub jd: f64,
    #[arg(long)] pub lat: f64,
    #[arg(long)] pub lon: f64,
    #[arg(long)] pub horary: Option<u16>,
    #[arg(long)] pub ayanamsa: Option<i32>,
    #[arg(long)] pub json: bool,
}

pub fn handle_kp_cli(a: KpArgs) -> RecoveryResult<()> {
    run_research(
        ResearchCommand::KpChart { jd_ut: a.jd, lat: a.lat, lon: a.lon, horary_number: a.horary, ayanamsa_id: a.ayanamsa },
        a.json,
        |res| {
            if let ResearchResult::KpChart { report } = res {
                println!("=== KP Chart (Asc {}-{}-{}-{} #{} / Ayanamsa {}) ===", report.asc_kp.sign_lord, report.asc_kp.star_lord, report.asc_kp.sub_lord, report.asc_kp.sub_sub_lord, report.asc_kp.kp_249_number, report.ayanamsa_id);
                for b in &report.bodies {
                    println!("  {:10} {:11} -> {}-{}-{}-{} (#{})", b.label, b.sign, b.sign_lord, b.star_lord, b.sub_lord, b.sub_sub_lord, b.kp_249_number);
                }
            }
        },
    )
}

// ── 7–8. TROPICAL & MASTER ───────────────────────────────────────────────────

#[derive(Args, Debug, Clone)]
pub struct TropicalArgs {
    #[command(subcommand)]
    pub action: TropicalSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum TropicalSubcommand {
    Dignity {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long, default_value = "egyptian")] bounds: String,
        #[arg(long)] json: bool,
    },
    Antiscia {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long)] modern: bool,
        #[arg(long)] json: bool,
    },
    Profections {
        #[arg(long)] birth_jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long)] target_jd: f64,
        #[arg(long, default_value = "W")] hsys: String,
        #[arg(long)] json: bool,
    },
    Distributions {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "W")] hsys: String,
        #[arg(long, default_value = "naibod")] key: String,
        #[arg(long, default_value_t = 100.0)] span: f64,
        #[arg(long)] json: bool,
    },
    PrimaryDirections {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long, default_value = "naibod")] key: String,
        #[arg(long, default_value_t = 80.0)] max_age: f64,
        #[arg(long)] json: bool,
    },
    Return {
        #[arg(long)] birth_jd: f64, #[arg(long)] after_jd: f64,
        #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long)] lunar: bool,
        #[arg(long)] json: bool,
    },
    Harmonics {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value_t = 12)] max_n: u16,
        #[arg(long)] json: bool,
    },
    LocalSpace {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long)] json: bool,
    },
    Dial90 {
        #[arg(long)] jd: f64, #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long)] json: bool,
    },
    Progressed {
        #[arg(long)] birth_jd: f64, #[arg(long)] target_jd: f64,
        #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        /// Progress the angles by solar arc instead of casting them for the progressed moment
        #[arg(long)] solar_arc_angles: bool,
        #[arg(long)] json: bool,
    },
    SolarArc {
        #[arg(long)] birth_jd: f64, #[arg(long)] target_jd: f64,
        #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long)] json: bool,
    },
    PlanetReturn {
        #[arg(long)] birth_jd: f64, #[arg(long)] after_jd: f64,
        #[arg(long)] lat: f64, #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long, default_value = "Sun")] body: String,
        #[arg(long)] json: bool,
    },
}

pub fn handle_tropical_cli(args: TropicalArgs) -> RecoveryResult<()> {
    match args.action {
        TropicalSubcommand::Dignity { jd, lat, lon, hsys, bounds, json } => {
            let b = match parse_bounds(&bounds) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let cfg = TropicalDignityConfig { bounds: b, ..Default::default() };
            run_research(
                ResearchCommand::TropicalDignity { jd_ut: jd, lat, lon, hsys, config: cfg },
                json,
                |res| {
                    if let ResearchResult::TropicalDignity { report } = res {
                        println!("=== Tropical Essential Dignities (Day={}) ===", report.is_day_chart);
                        for p in &report.profiles {
                            println!("  {:8} {:11} H{:02} score={:+} peregrine={}", p.planet.name(), p.sign_name, p.house, p.score, p.peregrine);
                        }
                    }
                },
            )
        }
        TropicalSubcommand::Antiscia { jd, lat, lon, hsys, modern, json } => run_research(
            ResearchCommand::Antiscia {
                jd_ut: jd, lat, lon, hsys, sidereal_ayanamsa: None,
                profile: if modern { AntisciaOrbProfile::ModernBroad } else { AntisciaOrbProfile::ClassicalTight },
                custom_orb: None,
            },
            json,
            |res| {
                if let ResearchResult::Antiscia { report } = res {
                    println!("Antiscia: {} points, {} tight contacts (max orb {:.1}°)", report.points.len(), report.contacts.len(), report.max_orb_deg);
                }
            },
        ),
        TropicalSubcommand::Profections { birth_jd, lat, lon, target_jd, hsys, json } => run_research(
            ResearchCommand::Profections { birth_jd_ut: birth_jd, lat, lon, hsys, target_jd, firdaria_system: FirdariaSystem::AbuMashar },
            json,
            |res| {
                if let ResearchResult::Profections { summary } = res {
                    println!("Age {}: Annual H{} ({} / {}) | Firdaria: {} ({})", summary.age_years, summary.annual_house, summary.annual_sign, summary.lord_of_year.name(), summary.firdaria_major, summary.firdaria_detail);
                }
            },
        ),
        TropicalSubcommand::Distributions { jd, lat, lon, hsys, key, span, json } => {
            let dk = match parse_direction_key(&key) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            run_research(
                ResearchCommand::Distributions { jd_ut: jd, lat, lon, hsys, bounds_profile: BoundsProfile::Egyptian, key: dk, span_years: span },
                json,
                |res| {
                    if let ResearchResult::Distributions { report } = res {
                        println!("Distributions through bounds: {} steps (polar={})", report.steps.len(), report.polar_regime);
                    }
                },
            )
        }
        TropicalSubcommand::PrimaryDirections { jd, lat, lon, hsys, key, max_age, json } => {
            let dk = match parse_direction_key(&key) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            run_research(
                ResearchCommand::PrimaryDirections { jd_ut: jd, lat, lon, hsys, key: dk, max_age_years: max_age },
                json,
                |res| {
                    if let ResearchResult::PrimaryDirections { report } = res {
                        println!("Primary Directions ({:?}): {} hits (polar={})", report.key, report.hits.len(), report.polar_regime);
                    }
                },
            )
        }
        TropicalSubcommand::Return { birth_jd, after_jd, lat, lon, lunar, json } => run_research(
            ResearchCommand::SolarOrLunarReturn { birth_jd_ut: birth_jd, after_jd_ut: after_jd, lat, lon, kind: if lunar { ReturnKind::Lunar } else { ReturnKind::Solar } },
            json,
            |res| {
                if let ResearchResult::SolarOrLunarReturn { report } = res {
                    println!("{:?} Return: {} (target {:.4}°)", report.kind, report.return_utc, report.target_lon_deg);
                }
            },
        ),
        TropicalSubcommand::Harmonics { jd, lat, lon, max_n, json } => run_research(
            ResearchCommand::HarmonicSpectrum { jd_ut: jd, lat, lon, hsys: "P".into(), max_n },
            json,
            |res| {
                if let ResearchResult::HarmonicSpectrum { report } = res {
                    println!("Harmonic Spectrum ({} bodies, {} harmonics)", report.body_count, report.harmonics.len());
                }
            },
        ),
        TropicalSubcommand::LocalSpace { jd, lat, lon, json } => run_research(
            ResearchCommand::LocalSpace { jd_ut: jd, lat, lon, hsys: "P".into() },
            json,
            |res| {
                if let ResearchResult::LocalSpace { report } = res {
                    println!("Local Space Rays: {}", report.local_space_rays.len());
                }
            },
        ),
        TropicalSubcommand::Dial90 { jd, lat, lon, json } => run_research(
            ResearchCommand::Uranian90Dial { jd_ut: jd, lat, lon, hsys: "P".into() },
            json,
            |res| {
                if let ResearchResult::Uranian90Dial { entries } = res {
                    println!("Uranian 90° Dial entries: {}", entries.len());
                }
            },
        ),
        TropicalSubcommand::Progressed { birth_jd, target_jd, lat, lon, hsys, solar_arc_angles, json } => run_research(
            ResearchCommand::SecondaryProgression {
                birth_jd_ut: birth_jd,
                target_jd_ut: target_jd,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa: None,
                rate: Default::default(),
                angles: if solar_arc_angles { ProgressedAngles::SolarArc } else { ProgressedAngles::Quotidian },
            },
            json,
            |res| {
                if let ResearchResult::SecondaryProgression { chart } = res {
                    println!(
                        "Secondary Progressed chart: {} (ASC {:.4}°, MC {:.4}°)",
                        chart.utc_datetime, chart.asc, chart.mc
                    );
                    for p in &chart.planets {
                        println!("  {:10} {:.4}° {}", p.name, p.lon, p.sign_name);
                    }
                }
            },
        ),
        TropicalSubcommand::SolarArc { birth_jd, target_jd, lat, lon, hsys, json } => run_research(
            ResearchCommand::SolarArcDirections {
                birth_jd_ut: birth_jd,
                target_jd_ut: target_jd,
                lat,
                lon,
                hsys,
                sidereal_ayanamsa: None,
            },
            json,
            |res| {
                if let ResearchResult::SolarArcDirections { chart } = res {
                    println!(
                        "Solar Arc directed chart: {} ({})",
                        chart.utc_datetime, chart.zodiac_mode
                    );
                    for p in &chart.planets {
                        println!("  {:10} {:.4}° {}", p.name, p.lon, p.sign_name);
                    }
                }
            },
        ),
        TropicalSubcommand::PlanetReturn { birth_jd, after_jd, lat, lon, hsys, body, json } => {
            let body_id = match crate::bodies::parse_body_spec(&body) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            run_research(
                ResearchCommand::PlanetaryReturn {
                    birth_jd_ut: birth_jd,
                    after_jd_ut: after_jd,
                    lat,
                    lon,
                    hsys,
                    body_id,
                    sidereal_ayanamsa: None,
                },
                json,
                |res| {
                    if let ResearchResult::PlanetaryReturn { report } = res {
                        println!(
                            "{} return: {} (target {:.4}°)",
                            report.body_name, report.return_utc, report.target_lon_deg
                        );
                    }
                },
            )
        }
    }
}

#[derive(Args, Debug, Clone)]
pub struct MasterArgs {
    #[arg(long)] pub jd: f64,
    #[arg(long)] pub lat: f64,
    #[arg(long)] pub lon: f64,
    #[arg(long, default_value = "P")] pub hsys: String,
    #[arg(long, default_value = "medieval")] pub lens: String,
    #[arg(long, conflicts_with = "no_modern_planets")] pub allow_modern_planets: bool,
    #[arg(long, conflicts_with = "allow_modern_planets")] pub no_modern_planets: bool,
    #[arg(long)] pub json: bool,
}

pub fn handle_master_cli(a: MasterArgs) -> RecoveryResult<()> {
    let lens = match a.lens.trim().to_ascii_lowercase().as_str() {
        "hellenistic" | "porphyry" => MasterLens::Hellenistic,
        "modern" => MasterLens::Modern,
        "vedic" | "jyotish" => MasterLens::Vedic,
        "astronomy" => MasterLens::Astronomy,
        _ => MasterLens::Medieval,
    };
    let allow_modern_planets = if a.allow_modern_planets {
        true
    } else if a.no_modern_planets {
        false
    } else {
        crate::ui_theme::get_ui_preferences().default_chart_settings.allow_modern_master_of_nativity
    };
    let config = MasterOfNativityConfig {
        lens,
        allow_modern_planets,
        ..Default::default()
    };
    run_research(
        ResearchCommand::MasterOfNativity { jd_ut: a.jd, lat: a.lat, lon: a.lon, hsys: a.hsys, config },
        a.json,
        |res| {
            if let ResearchResult::MasterOfNativity { report } = res {
                println!("=== {} ===", report.headline_badge);
                println!("  Master of Nativity: {} ({})", report.master_planet.name(), report.master_basis);
                println!("  Almuten Figuris: {} (raw leader {}, essential checksum {})", report.almuten_winner.name(), report.almuten_raw_leader.name(), report.essential_checksum);
                println!("  Modern outer planets: {}", if report.allow_modern_planets { "enabled (Uranus/Neptune/Pluto co-rulers)" } else { "disabled (classical 7 only)" });
                println!("  Predominator: {} ({}) | Oikodespotes: {} | Bound: {} | Kurios: {} | Firmicus: {} | Chart Ruler: {}", report.predominator_name, report.predominator_sign, report.oikodespotes_winner.name(), report.oikodespotes_bound.name(), report.kurios_winner.name(), report.firmicus_dominus.name(), report.chart_ruler.name());
            }
        },
    )
}

// ── 9–10. QUERY & FIND ───────────────────────────────────────────────────────

#[derive(Args, Debug, Clone)]
pub struct QueryArgs {
    #[command(subcommand)]
    pub action: QuerySubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum QuerySubcommand {
    /// Run a temporal multi-condition query (inline conditions or --spec-json)
    Run {
        #[arg(long)] spec_json: Option<String>,
        #[arg(long)] birth_jd: Option<f64>,
        #[arg(long, default_value_t = 0.0)] lat: f64,
        #[arg(long, default_value_t = 0.0)] lon: f64,
        #[arg(long)] start_jd: Option<f64>,
        #[arg(long)] end_jd: Option<f64>,
        #[arg(long)] profection_house: Option<u8>,
        #[arg(long)] transit_body: Option<i32>,
        #[arg(long)] transit_sign: Option<usize>,
        #[arg(long)] json: bool,
    },
    /// List saved temporal queries in $PARABOLA_VAULT/queries/
    List { #[arg(long)] json: bool },
    /// Delete a saved temporal query by ID
    Delete {
        #[arg(long)] id: String,
        #[arg(long)] json: bool,
    },
}

pub fn handle_query_cli(args: QueryArgs) -> RecoveryResult<()> {
    match args.action {
        QuerySubcommand::Run { spec_json, birth_jd, lat, lon, start_jd, end_jd, profection_house, transit_body, transit_sign, json } => {
            let spec: TemporalQuerySpec = if let Some(raw) = spec_json {
                match serde_json::from_str(&raw) {
                    Ok(v) => v,
                    Err(e) => return cli_err(format!("Invalid --spec-json: {e}")),
                }
            } else {
                let bjd = match birth_jd {
                    Some(v) => v,
                    None => return cli_err("--birth-jd or --spec-json required"),
                };
                let sjd = start_jd.unwrap_or(bjd);
                let ejd = end_jd.unwrap_or(sjd + 365.25 * 5.0);
                let mut preds = Vec::new();
                if let Some(h) = profection_house {
                    preds.push(TemporalPredicate::AnnualProfection { house: h });
                }
                if let (Some(body_id), Some(sign)) = (transit_body, transit_sign) {
                    preds.push(TemporalPredicate::TransitInSign { body_id, sign });
                }
                if preds.is_empty() {
                    preds.push(TemporalPredicate::AnnualProfection { house: 1 });
                }
                TemporalQuerySpec {
                    id: "cli_query".into(),
                    name: "CLI Temporal Query".into(),
                    birth_jd_ut: bjd,
                    birth_lat: lat,
                    birth_lon: lon,
                    sidereal_ayanamsa: None,
                    start_jd: sjd,
                    end_jd: ejd,
                    predicates: preds,
                    min_duration_days: None,
                }
            };
            run_research(
                ResearchCommand::RunTemporalQuery { spec },
                json,
                |res| {
                    if let ResearchResult::TemporalQueryResult { report } = res {
                        println!("Temporal Query '{}' -> {} matching intervals ({} pipeline stages)", report.query_name, report.matches.len(), report.trace.len());
                        for m in report.matches.iter().take(20) {
                            println!("  {} .. {} ({:.2}d)", m.start_utc, m.end_utc, m.duration_days);
                        }
                    }
                },
            )
        }
        QuerySubcommand::List { json } => run_research(
            ResearchCommand::ListTemporalQueries,
            json,
            |res| {
                if let ResearchResult::TemporalQueryList { queries } = res {
                    println!("Saved temporal queries: {}", queries.len());
                    for q in queries {
                        println!("  {} — {}", q.id, q.name);
                    }
                }
            },
        ),
        QuerySubcommand::Delete { id, json } => run_research(
            ResearchCommand::DeleteTemporalQuery { query_id: id },
            json,
            |res| {
                if let ResearchResult::TemporalQueryDeleted { deleted } = res {
                    println!("Deleted: {deleted}");
                }
            },
        ),
    }
}

#[derive(Args, Debug, Clone)]
pub struct FindArgs {
    /// Search phrase across Observatory features, KB articles, Cases & saved temporal queries
    pub query: String,
    #[arg(long)] pub category: Option<String>,
    #[arg(long)] pub no_kb: bool,
    #[arg(long)] pub cases: bool,
    #[arg(long)] pub json: bool,
}

pub fn handle_find_cli(a: FindArgs) -> RecoveryResult<()> {
    run_research(
        ResearchCommand::SearchUniversal {
            query: a.query,
            category_filter: a.category,
            include_kb: !a.no_kb,
            include_cases: a.cases,
            include_saved_queries: true,
        },
        a.json,
        |res| {
            if let ResearchResult::UniversalSearchHits { hits } = res {
                println!("Universal matches: {}", hits.len());
                for h in hits {
                    println!("  [{}:{}] {} — {}", h.result_kind, h.id, h.title, h.subtitle);
                }
            }
        },
    )
}

// ── Electional / Horary / Planetary Hours / Decumbiture / Mundane ───────────

#[derive(Args, Debug, Clone)]
pub struct ElectionArgs {
    #[command(subcommand)]
    pub action: ElectionSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum ElectionSubcommand {
    /// Search a date range for the best electional windows
    Search {
        #[arg(long)] start_jd: f64,
        #[arg(long)] end_jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value = "general")] category: String,
        #[arg(long, default_value_t = 60)] step_minutes: u32,
        #[arg(long, default_value_t = 10)] max_results: usize,
        #[arg(long, default_value_t = 55.0)] min_score: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long)] horary: bool,
        #[arg(long, default_value_t = 7)] quesited_house: u8,
        #[arg(long)] json: bool,
    },
    /// Unequal planetary hours around a moment
    Hours {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long)] json: bool,
    },
    /// Classical horary judgment for a question's chart
    Horary {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long, default_value_t = 7)] quesited_house: u8,
        #[arg(long)] minor: bool,
        #[arg(long)] json: bool,
    },
    /// Decumbiture (medical crisis) report
    Decumbiture {
        #[arg(long)] jd: f64,
        #[arg(long)] lat: f64,
        #[arg(long)] lon: f64,
        #[arg(long, default_value = "P")] hsys: String,
        #[arg(long)] json: bool,
    },
    /// Aries ingresses and Jupiter–Saturn grand conjunctions
    Mundane {
        #[arg(long)] start_jd: f64,
        #[arg(long)] end_jd: f64,
        #[arg(long)] json: bool,
    },
    /// Save a reminder for a custom election, `lead_minutes` before it
    AlertSet {
        #[arg(long)] target_jd: f64,
        #[arg(long, default_value = "Custom election")] title: String,
        #[arg(long, default_value = "custom")] category: String,
        #[arg(long, default_value_t = 60)] lead_minutes: u32,
        #[arg(long, default_value = "")] note: String,
        #[arg(long)] score: Option<f64>,
        #[arg(long)] json: bool,
    },
    /// List saved election alerts
    AlertList {
        #[arg(long)] json: bool,
    },
    /// Delete a saved election alert by id
    AlertDelete {
        #[arg(long)] id: String,
        #[arg(long)] json: bool,
    },
    /// List election alerts that are currently due
    AlertDue {
        #[arg(long)] now_jd: f64,
        #[arg(long)] json: bool,
    },
}

pub fn handle_election_cli(a: ElectionArgs) -> RecoveryResult<()> {
    match a.action {
        ElectionSubcommand::Search {
            start_jd,
            end_jd,
            lat,
            lon,
            category,
            step_minutes,
            max_results,
            min_score,
            hsys,
            horary,
            quesited_house,
            json,
        } => {
            let cat = match parse_election_category(&category) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            run_research(
                ResearchCommand::ElectionalSearch {
                    config: ElectionConfig {
                        category: cat,
                        start_jd_ut: start_jd,
                        end_jd_ut: end_jd,
                        lat,
                        lon,
                        hsys,
                        step_minutes,
                        max_results,
                        min_score,
                        veto_void_of_course: true,
                        include_horary_judgment: horary,
                        horary_quesited_house: quesited_house,
                    },
                },
                json,
                |res| {
                    if let ResearchResult::ElectionalSearch { report } = res {
                        println!("{}", report.disclaimer);
                        println!(
                            "Scanned {} charts for {}; {} candidate(s).",
                            report.scanned_charts,
                            report.category.label(),
                            report.candidates.len()
                        );
                        for c in &report.candidates {
                            println!(
                                "  {} score={:.1} ({}) day={} hour={} Moon={} {}",
                                c.utc,
                                c.score,
                                c.grade,
                                c.planetary_day_ruler,
                                c.planetary_hour_ruler,
                                c.moon_sign,
                                c.moon_phase
                            );
                        }
                    }
                },
            )
        }
        ElectionSubcommand::Hours { jd, lat, lon, json } => run_research(
            ResearchCommand::PlanetaryHours { jd_ut: jd, lat, lon },
            json,
            |res| {
                if let ResearchResult::PlanetaryHours { report } = res {
                    if report.polar_regime {
                        println!(
                            "Planetary hours undefined: {}",
                            report.status_note.as_deref().unwrap_or("polar regime")
                        );
                        return;
                    }
                    println!("Day ruler: {}", report.day_ruler.as_deref().unwrap_or("?"));
                    if let (Some(sr), Some(ss)) = (report.sunrise_jd_ut, report.sunset_jd_ut) {
                        println!("Sunrise JD {sr:.5}, sunset JD {ss:.5}");
                    }
                    for h in &report.hours {
                        println!(
                            "  {:02} {} {:8} {} → {}",
                            h.index + 1,
                            if h.is_day { "day " } else { "night" },
                            h.ruler,
                            h.start_utc,
                            h.end_utc
                        );
                    }
                }
            },
        ),
        ElectionSubcommand::Horary { jd, lat, lon, hsys, quesited_house, minor, json } => {
            run_research(
                ResearchCommand::HoraryJudgment {
                    jd_ut: jd,
                    lat,
                    lon,
                    hsys,
                    quesited_house,
                    include_minor_aspects: minor,
                    sidereal_ayanamsa: None,
                },
                json,
                |res| {
                    if let ResearchResult::HoraryJudgment { report } = res {
                        println!(
                            "Verdict: {} — querent {} / quesited {}",
                            report.verdict, report.querent.planet, report.quesited.planet
                        );
                        if report.moon_void_of_course {
                            println!("Moon is void of course.");
                        }
                        for n in &report.notes {
                            println!("  • {n}");
                        }
                    }
                },
            )
        }
        ElectionSubcommand::Decumbiture { jd, lat, lon, hsys, json } => run_research(
            ResearchCommand::Decumbiture {
                jd_ut: jd,
                lat,
                lon,
                hsys,
                config: Default::default(),
                sidereal_ayanamsa: None,
            },
            json,
            |res| {
                if let ResearchResult::Decumbiture { report } = res {
                    println!(
                        "Severity: {} — 6th lord {}, Asc lord {}, 8th lord {}, 12th lord {}",
                        report.severity,
                        report.illness_house_lord,
                        report.ascendant_lord,
                        report.death_house_lord,
                        report.twelfth_house_lord
                    );
                    println!("Moon: {} ({})", report.moon_sign, report.moon_phase);
                    for d in &report.crisis_days {
                        println!("  day {} {} {} — {}", d.day, d.utc, d.moon_phase, d.note);
                    }
                }
            },
        ),
        ElectionSubcommand::Mundane { start_jd, end_jd, json } => run_research(
            ResearchCommand::MundaneReport { start_jd_ut: start_jd, end_jd_ut: end_jd },
            json,
            |res| {
                if let ResearchResult::MundaneReport { report } = res {
                    println!(
                        "{} Aries ingress(es), {} grand conjunction(s)",
                        report.ingresses.len(),
                        report.grand_conjunctions.len()
                    );
                    for i in &report.ingresses {
                        println!("  ingress {} at {}", i.year, i.utc);
                    }
                    for c in &report.grand_conjunctions {
                        println!(
                            "  conjunction #{} {} {} trigon_shift={}",
                            c.cycle_number, c.utc, c.sign_name, c.trigon_shift
                        );
                    }
                }
            },
        ),
        ElectionSubcommand::AlertSet {
            target_jd,
            title,
            category,
            lead_minutes,
            note,
            score,
            json,
        } => {
            let created = crate::patterns::current_utc_jd();
            let alert = ElectionAlert {
                id: format!("election-{}", target_jd.round() as i64),
                title,
                category,
                target_jd_ut: target_jd,
                target_utc: crate::dasha::jd_to_iso_utc(target_jd),
                lead_minutes,
                created_utc: crate::dasha::jd_to_iso_utc(created),
                note,
                delivered: false,
                dismissed: false,
                score,
            };
            run_research(
                ResearchCommand::SetElectionAlert { alert },
                json,
                |res| {
                    if let ResearchResult::ElectionAlerts { alerts } = res {
                        println!("Election alerts saved: {}", alerts.len());
                    }
                },
            )
        }
        ElectionSubcommand::AlertList { json } => run_research(
            ResearchCommand::ListElectionAlerts,
            json,
            |res| {
                if let ResearchResult::ElectionAlerts { alerts } = res {
                    println!("Election alerts: {}", alerts.len());
                    for a in alerts {
                        println!(
                            "  [{}] {} {} (lead {}m, delivered={})",
                            a.id, a.target_utc, a.title, a.lead_minutes, a.delivered
                        );
                    }
                }
            },
        ),
        ElectionSubcommand::AlertDelete { id, json } => run_research(
            ResearchCommand::DeleteElectionAlert { id },
            json,
            |res| {
                if let ResearchResult::ElectionAlertDeleted { deleted } = res {
                    println!("Deleted: {deleted}");
                }
            },
        ),
        ElectionSubcommand::AlertDue { now_jd, json } => run_research(
            ResearchCommand::DueElectionAlerts { now_jd_ut: now_jd },
            json,
            |res| {
                if let ResearchResult::ElectionAlerts { alerts } = res {
                    println!("Due election alerts: {}", alerts.len());
                    for a in alerts {
                        println!("  [{}] {} {}", a.id, a.target_utc, a.title);
                    }
                }
            },
        ),
    }
}
