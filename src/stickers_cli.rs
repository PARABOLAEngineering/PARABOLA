//! CLI subcommands for Astrological Sticker, Rich Message & Cast Stage Rendering
//! (`parabola stickers ...`).

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::stickers::RenderStickerRequest;
use crate::timeline::parse_flexible_timeline_date;

#[derive(Args)]
pub struct StickerArgs {
    #[command(subcommand)]
    pub action: StickerSubcommand,
}

#[derive(Subcommand)]
pub enum StickerSubcommand {
    /// List available rich astrological sticker templates
    Templates {
        #[arg(long)]
        json: bool,
    },
    /// Render a single die-cut PNG sticker with rich deep link & alt text
    Render {
        #[arg(long, default_value = "natal_wheel")]
        template: String,
        #[arg(long, allow_hyphen_values = true, default_value = "now")]
        jd: String,
        #[arg(long, allow_hyphen_values = true, default_value_t = 51.4779)]
        lat: f64,
        #[arg(long, allow_hyphen_values = true, default_value_t = -0.0015)]
        lon: f64,
        #[arg(long, default_value = "W")]
        hsys: String,
        #[arg(long)]
        houseless: bool,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        out: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Stage the full sticker pack + 96x96 tray icon + manifest.json
    Pack {
        #[arg(long, default_value = "/tmp/parabola_stickers")]
        out_dir: String,
        #[arg(long, allow_hyphen_values = true, default_value = "now")]
        jd: String,
        #[arg(long, allow_hyphen_values = true, default_value_t = 51.4779)]
        lat: f64,
        #[arg(long, allow_hyphen_values = true, default_value_t = -0.0015)]
        lon: f64,
        #[arg(long, default_value = "W")]
        hsys: String,
        #[arg(long)]
        houseless: bool,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

pub fn handle_stickers_cli(args: StickerArgs) -> RecoveryResult<()> {
    match args.action {
        StickerSubcommand::Templates { json } => {
            let list = match dispatch_intent_traced(&Command::ListStickerTemplates) {
                CommandResult::StickerTemplatesListed { templates } => templates,
                CommandResult::Error { reason } => return cli_err(reason),
                _ => return cli_err("Unexpected response listing sticker templates"),
            };
            if json {
                println!("{}", serde_json::to_string_pretty(&list).unwrap_or_default());
            } else {
                println!("=== PARABOLA Sticker Templates ===");
                for t in list {
                    println!(
                        "  {:<16} | {}x{} | {}",
                        t.id, t.recommended_width, t.recommended_height, t.title
                    );
                }
            }
            RecoveryResult::Success(())
        }
        StickerSubcommand::Render {
            template,
            jd,
            lat,
            lon,
            hsys,
            houseless,
            title,
            out,
            json,
        } => {
            let jd_ut = match parse_flexible_timeline_date(&jd) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            let request = RenderStickerRequest {
                template,
                jd_ut,
                has_location: !houseless,
                lat,
                lon,
                hsys,
                title,
                output_path: out,
                ..Default::default()
            };
            match dispatch_intent_traced(&Command::RenderAstroSticker { request }) {
                CommandResult::StickerRendered { payload } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&payload).unwrap_or_default()
                        );
                    } else {
                        println!("Rendered {} ({}x{})", payload.template, payload.width, payload.height);
                        println!("Deep Link : {}", payload.deep_link_uri);
                        println!("Alt Text  : {}", payload.alt_text);
                        println!("BLAKE3    : {}", payload.blake3_hex);
                        if let Some(p) = payload.output_path {
                            println!("Saved     : {p}");
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response rendering sticker"),
            }
        }
        StickerSubcommand::Pack {
            out_dir,
            jd,
            lat,
            lon,
            hsys,
            houseless,
            title,
            json,
        } => {
            let jd_ut = match parse_flexible_timeline_date(&jd) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            match dispatch_intent_traced(&Command::StageStickerPack {
                output_dir: out_dir,
                jd_ut,
                has_location: !houseless,
                lat,
                lon,
                hsys,
                title,
                custom: Vec::new(),
            }) {
                CommandResult::StickerPackStaged { manifest } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&manifest).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Staged {} stickers -> {}",
                            manifest.items.len(),
                            manifest.manifest_path
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected response staging sticker pack"),
            }
        }
    }
}
