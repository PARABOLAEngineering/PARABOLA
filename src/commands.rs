use crate::backup_cli::BackupArgs;
use crate::dasha_cli::DashaArgs;
use crate::widgets_cli::WidgetArgs;
use crate::export_cli::ExportArgs;
use crate::import_cli::{CaseCliArgs, ImportArgs};
use crate::knowledge_cli::KnowledgeArgs;
use crate::lan_cli::LanArgs;
use crate::media_cli::MediaArgs;
use crate::notify_cli::NotifyArgs;
use crate::patterns_cli::PatternArgs;
use crate::recon_cli::ReconArgs;
use crate::script_cli::ScriptArgs;
use crate::sidereal_cli::{LaminarSubcommand, SiderealArgs};
use crate::stickers_cli::StickerArgs;
use crate::timeline_cli::TimelineArgs;
use crate::ui_cli::{
    A11yArgs, AsteroidArgs, DefaultsArgs, PartsArgs, ProfileArgs, StarsArgs, ThemeArgs,
    WorkspaceArgs,
};
use crate::vault_cli::VaultArgs;
use crate::winding_cli::WindArgs;
use clap::{Parser, Subcommand};

#[derive(Parser)]
#[command(name = "parabola")]
#[command(about = "PARABOLA CLI — Clean-Room Rust Laminar One DE441 Kernel")]
pub struct Cli {
    /// Show benchmark timings and execution trace
    #[arg(long, global = true)]
    pub benchmark: bool,

    /// Display Apache-2.0 license, ephemeris provenance & third-party notices
    #[arg(long, global = true)]
    pub license: bool,

    #[command(subcommand)]
    pub command: Option<Commands>,
}

#[derive(Subcommand)]
pub enum Commands {
    Ops {
        #[command(subcommand)]
        sub: OpsSub,
    },
    Import {
        file: String,
    },
    ComputeCase {
        file: String,
    },
    /// Execute any single-string or JSON intent expression via the core intent bus
    Intent {
        expr: String,
    },
    /// Synastry suite: overlay, verdict, sign bonds, classic checks, composite & Davison charts
    #[command(alias = "syn")]
    Synastry(crate::synastry_cli::SynastryArgs),
    /// Advanced sidereal engine commands (Laminar One)
    Sidereal(SiderealArgs),
    /// Laminar One subsystem commands
    #[command(alias = "laminar-one")]
    Laminar {
        #[command(subcommand)]
        inner: LaminarSubcommand,
    },
    /// Internal headless video rendering, benchmarking & verification pipeline
    Media(MediaArgs),
    /// All-time celestial aspect search, Moon-phase separation, alerts & knowledgebase
    Patterns(PatternArgs),
    /// Apple HIG, Colorblind & custom UI themes with WCAG 2.1 contrast auditing
    Theme(ThemeArgs),
    /// Screen-reader astrological narration & 12-hour clock-face wheel accessibility
    A11y(A11yArgs),
    /// Full-vault manual file, iCloud & Google Drive backup and restore
    Backup(BackupArgs),
    /// Reusable YouTube-style chart timeline scrubber & auto-generated span manifests
    Timeline(TimelineArgs),
    /// Continuous watch-hand planet winding by signed unwrapped angle
    Wind(WindArgs),
    /// Die-cut astrological stickers, Google Messages / iMessage packs & HD cast frames
    Stickers(StickerArgs),
    /// NASA-grounded Knowledgebase, planetary phenomena & public-domain classical library
    #[command(alias = "kb")]
    Knowledge(KnowledgeArgs),
    /// Default chart calculation settings (22 house systems, zodiac, harmonics, bodies, wheels)
    Defaults(DefaultsArgs),
    /// Investigator profile & first-run personal natal case setup
    Profile(ProfileArgs),
    /// Universal rival chart mass-import & AI screen/web birth data extraction
    #[command(alias = "rival-import")]
    MassImport(ImportArgs),
    /// Manage Vault Cases, move/copy charts across Cases, and attach charts to new Cases
    Case(CaseCliArgs),
    /// Browser Recon Tool Native Messaging host, manifest installer & GUI launcher
    Recon(ReconArgs),
    /// Multi-tab browser workspace preferences & multi-window desktop launcher
    #[command(alias = "ws")]
    Workspace(WorkspaceArgs),
    /// Catalog & calculation of traditional & modern Arabic Parts (Lots)
    #[command(alias = "arabic-parts")]
    Parts(PartsArgs),
    /// Fixed Stars catalog, epoch precession & conjunction detection
    #[command(alias = "fixed-stars")]
    Stars(StarsArgs),
    /// NASA/JPL NAIF 300-asteroid ephemeris catalog, chart positions & aspect scanner
    #[command(alias = "ast")]
    Asteroids(AsteroidArgs),
    /// Display Apache-2.0 license, ephemeris provenance & third-party notices
    License {
        #[arg(long)]
        json: bool,
    },
    /// Full-vault & selective case/chart/note/media encryption (Argon2id + XChaCha20-Poly1305)
    Vault(VaultArgs),
    /// Cross-platform astrological alerts & advance notifications bus
    Notify(NotifyArgs),
    /// PARABOLA PowerGlove (`powerglove-v1`) engine, guide & `.pcalc.json` Case artifacts
    Script(ScriptArgs),
    /// Multi-format chart, case, ZR, ACG, ephemeris & calculation export
    Export(ExportArgs),
    /// Authenticated LAN WebSocket server, unlimited device pairing & two-way Vault sync
    Lan(LanArgs),
    /// Vedic Dashas (Vimshottari 120y / Yogini 36y) and North/South Indian Square Charts
    Dasha(DashaArgs),
    /// Cross-platform OS widgets (Vedic/Tropical/Hybrid presets, Custom modular & powerglove-v1)
    Widget(WidgetArgs),
    /// Advanced Jyotish suite (Vargas D1-D150, Shadbala, Ashtakavarga, Yogas, Specials, Sudarshana, Nakshatra, Kalachakra)
    Jyotish(crate::research_cli::JyotishArgs),
    /// Jaimini Sutras (Karakas, Karakamsa/Svamsa, Arudhas, Rashi Drishti, Argala, Chara/Narayana Dashas)
    Jaimini(crate::research_cli::JaiminiArgs),
    /// Vedic Daily Panchanga (Tithi, Vara, Nakshatra, Yoga, Karana, Kalams, Choghadiya, Hora)
    Panchanga(crate::research_cli::PanchangaArgs),
    /// Electional Muhurta window scanner
    Muhurta(crate::research_cli::MuhurtaArgs),
    /// Tajika Varshaphala annual solar return, Muntha, Varshesha, 36 Sahams & Mudda/Patyayini Dashas
    #[command(alias = "varshaphala")]
    Tajika(crate::research_cli::TajikaArgs),
    /// Krishnamurti Paddhati (KP) 4-fold Sub-Lords & 249 Horary Prashna
    Kp(crate::research_cli::KpArgs),
    /// Tropical Research suite (Dignities, Antiscia, Profections, Distributions, Primary Directions, Returns, Harmonics, Dial)
    Tropical(crate::research_cli::TropicalArgs),
    /// Master of the Nativity (Almuten Figuris, Oikodespotes & Kurios)
    Master(crate::research_cli::MasterArgs),
    /// Multi-condition Temporal Research Query engine & Vault query management
    Query(crate::research_cli::QueryArgs),
    /// Universal discovery across Observatory features, KB articles, Cases & saved temporal queries
    Find(crate::research_cli::FindArgs),
    /// Electional search, planetary hours, horary, decumbiture, mundane cycles & alerts
    #[command(alias = "election")]
    Elections(crate::research_cli::ElectionArgs),
}

#[derive(Subcommand)]
pub enum OpsSub {
    /// List all operations
    List,

    /// Find ID by name
    Find { name: String },

    /// Show info on an opcode
    Info { id: u16 },
}
