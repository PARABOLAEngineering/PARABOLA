//! CLI subcommands for PARABOLA Knowledgebase, Physical Telemetry & Public-Domain Classical Library
//! (`parabola kb ...` / `parabola knowledge ...`).

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::knowledge::{KnowledgeArticle, KnowledgeFactoidInput, UserKnowledgeArticleInput};
use crate::timeline::parse_flexible_timeline_date;

#[derive(Args)]
pub struct KnowledgeArgs {
    #[command(subcommand)]
    pub action: KnowledgeSubcommand,
}

#[derive(Subcommand)]
pub enum KnowledgeSubcommand {
    /// List compiled NASA astronomical & astrological reference articles
    List {
        #[arg(long)]
        category: Option<String>,
        #[arg(long)]
        search: Option<String>,
        /// Filter by one or more tradition lenses (e.g. --lens astronomy,hellenistic)
        #[arg(long = "lens")]
        lens: Vec<String>,
        /// Filter by custom or user tag
        #[arg(long)]
        tag: Option<String>,
        /// Optional language code (en, es, fr, ja, el, ru, ar, pt_BR, hi, bn, mr, zh_Hans, zh_Hant, ko)
        #[arg(long)]
        lang: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Show a specific knowledgebase article by slug or deep link
    Show {
        slug: String,
        #[arg(long)]
        lang: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Show the Year of Life entry (profections, Day/Night Firdaria & recurring transits) for Age 0..=120
    Year {
        age: u32,
        #[arg(long)]
        json: bool,
    },
    /// Look up or search 360-degree Sabian Symbols (`parabola kb sabian "15° Leo"` or `--lon 134.5`)
    Sabian {
        /// Optional Sabian reference: e.g. "aries-1", "15° Leo", "kb://sabian/leo-15", or index 1..=360
        target: Option<String>,
        #[arg(long, allow_hyphen_values = true)]
        lon: Option<f64>,
        #[arg(long)]
        sign: Option<String>,
        #[arg(long)]
        degree: Option<u8>,
        #[arg(long)]
        search: Option<String>,
        /// Print full Knowledgebase article instead of compact Sabian card
        #[arg(long)]
        kb: bool,
        #[arg(long)]
        json: bool,
    },
    /// Contribute or update a custom knowledgebase entry under custom title, traditions, and tags
    Add {
        #[arg(long)]
        title: String,
        #[arg(long)]
        body: String,
        #[arg(long)]
        slug: Option<String>,
        #[arg(long, default_value = "")]
        subtitle: String,
        #[arg(long, default_value = "✎")]
        symbol: String,
        #[arg(long, default_value = "user_notes")]
        category: String,
        #[arg(long = "tradition")]
        tradition: Vec<String>,
        #[arg(long = "tag")]
        tag: Vec<String>,
        #[arg(long, default_value = "")]
        notes: String,
        #[arg(long)]
        json: bool,
    },
    /// Delete a user-contributed knowledgebase entry by slug
    Delete {
        slug: String,
        #[arg(long)]
        json: bool,
    },
    /// Attach a custom tradition-tagged factoid or note onto any built-in or user KB article
    FactoidAdd {
        slug: String,
        #[arg(long, default_value = "personal")]
        tradition: String,
        #[arg(long, default_value = "")]
        term: String,
        #[arg(long)]
        text: String,
        #[arg(long = "tag")]
        tag: Vec<String>,
        #[arg(long)]
        json: bool,
    },
    /// Remove a user-contributed factoid from an article by factoid ID
    FactoidDelete {
        slug: String,
        factoid_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Inspect or configure active tradition lenses ("astronomy", "hellenistic", "vedic", ...)
    Lenses {
        /// Enable or disable displaying all tradition lenses simultaneously
        #[arg(long)]
        all: Option<bool>,
        /// Explicitly set enabled tradition lenses (comma-separated)
        #[arg(long = "enable")]
        enable: Vec<String>,
        /// Toggle a single tradition lens on or off
        #[arg(long)]
        toggle: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Query live legacy ephemeris phase, elongation, magnitude, apsides & planetary seasons
    Phenomena {
        #[arg(long, allow_hyphen_values = true, default_value = "now")]
        jd: String,
        #[arg(long)]
        body_id: Option<i32>,
        #[arg(long)]
        json: bool,
    },
    /// List public-domain classical astrology & astronomy books
    Books {
        #[arg(long)]
        json: bool,
    },
    /// Export a bundled public-domain classical treatise as epub, pdf, or styled html
    BookExport {
        book_id: String,
        #[arg(long, default_value = "epub")]
        format: String,
        #[arg(long)]
        out: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Stage and open a classical book in the system's configured ebook, PDF, or web viewer
    BookOpen {
        book_id: String,
        /// auto | epub | pdf | html
        #[arg(long, default_value = "auto")]
        format: String,
    },
    /// Read or search inside a locally bundled public-domain ebook
    Read {
        book_id: String,
        #[arg(long, default_value_t = 0)]
        offset: usize,
        #[arg(long, default_value_t = 3000)]
        max_chars: usize,
        #[arg(long)]
        search: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

fn print_knowledge_article(article: &KnowledgeArticle, json: bool) {
    if json {
        println!("{}", serde_json::to_string_pretty(article).unwrap_or_default());
        return;
    }
    println!("{} ({})", article.title, article.slug);
    if !article.subtitle.is_empty() {
        println!("Subtitle : {}", article.subtitle);
    }
    println!("Deep Link: {}", article.deep_link_uri);
    if !article.traditions.is_empty() {
        println!("Lenses   : {}", article.traditions.join(", "));
    }
    if !article.user_tags.is_empty() {
        println!("Tags     : {}", article.user_tags.join(", "));
    }
    if let Some(id) = article.nasa_id.as_deref() {
        let credit = article.nasa_credit.as_deref().unwrap_or_default();
        let ref_label = if credit.contains("NASA") {
            "NASA Ref "
        } else {
            "Image Ref"
        };
        println!("{ref_label}: {id} ({credit})");
    }
    if !article.science_facts.is_empty() {
        let heading = if article.category == "years_of_life" {
            "Profection, Firdaria & Orbital Metrics:"
        } else if article.category == "sabian_symbols" {
            "Sabian Degree Coordinates & Structure:"
        } else if article.category == "signs" {
            "Zodiac Sign Dignities, Triplicities & Sector:"
        } else if article.category == "decans" {
            "Chaldean Face & Drekkana (D-3) Coordinates:"
        } else if article.category == "nakshatras" {
            "Nakshatra Span, Yogatārā, Vimshottari Lord & Padas:"
        } else if article.category == "houses" {
            "House / Bhāva Diurnal Geometry, Joys, Kārakas & Classifications:"
        } else {
            "Key NASA / IAU Facts:"
        };
        println!("\n{heading}");
        for f in &article.science_facts {
            println!("  - {}: {}", f.label, f.value);
        }
    }
    println!("\nContent:\n  {}", article.astronomy);
    if !article.astrology.is_empty() {
        println!("\nContext:\n  {}", article.astrology);
    }
    if !article.preparation_notes.is_empty() {
        println!("\nChart Checklist:\n  {}", article.preparation_notes);
    }
    if !article.factoids.is_empty() {
        println!("\nTradition Factoids & Terms ({}):", article.factoids.len());
        for f in &article.factoids {
            println!("  - [{}] {}: {}", f.tradition, f.term, f.text);
        }
    }
}

fn split_csv_flags(raw: Vec<String>) -> Vec<String> {
    let mut out = Vec::new();
    for item in raw {
        for part in item.split(',') {
            let trimmed = part.trim();
            if !trimmed.is_empty() {
                out.push(trimmed.to_string());
            }
        }
    }
    out
}

pub fn handle_knowledge_cli(args: KnowledgeArgs) -> RecoveryResult<()> {
    match args.action {
        KnowledgeSubcommand::List {
            category,
            search,
            lens,
            tag,
            lang,
            json,
        } => {
            let split_lenses = split_csv_flags(lens);
            let lenses = if split_lenses.is_empty() {
                None
            } else {
                Some(split_lenses)
            };
            crate::cli_dispatch!(
                &Command::ListKnowledgeArticles {
                    category,
                    search,
                    lenses,
                    tag,
                    lang,
                },
                CommandResult::KnowledgeArticles { articles } => {
                    crate::error::print_json_or(json, &articles, |list| {
                        println!("=== PARABOLA Knowledgebase ({} entries) ===", list.len());
                        for a in list {
                            let trad = a.traditions.join(",");
                            let tag_mark = if a.is_user_contributed { " [USER]" } else { "" };
                            println!(
                                "  {:<38} | {:<10} | {:<22} | {}{}",
                                a.slug, a.category, trad, a.title, tag_mark
                            );
                        }
                    });
                },
                "Unexpected response listing knowledgebase articles"
            )
        }
        KnowledgeSubcommand::Show { slug, lang, json } => crate::cli_dispatch!(
            &Command::GetKnowledgeArticle { slug, lang },
            CommandResult::KnowledgeArticleResult { article } => print_knowledge_article(&article, json),
            "Unexpected response fetching knowledgebase article"
        ),
        KnowledgeSubcommand::Year { age, json } => crate::cli_dispatch!(
            &Command::GetYearOfLife { age },
            CommandResult::KnowledgeArticleResult { article } => print_knowledge_article(&article, json),
            "Unexpected response fetching Year of Life entry"
        ),
        KnowledgeSubcommand::Sabian {
            target,
            lon,
            sign,
            degree,
            search,
            kb,
            json,
        } => {
            let has_single_lookup = target.is_some() || lon.is_some() || degree.is_some();
            if search.is_some() || !has_single_lookup {
                crate::cli_dispatch!(
                    &Command::ListSabianSymbols { sign, query: search },
                    CommandResult::SabianSymbolsListed { symbols } => {
                        crate::error::print_json_or(json, &symbols, |list| {
                            println!("=== PARABOLA 360° Sabian Symbols ({} matches) ===", list.len());
                            for s in list {
                                println!("  {:>3}/360 | {:<15} | {:<20} | {}", s.index, s.label, s.keyword, s.image_title);
                            }
                        });
                    },
                    "Unexpected response listing Sabian Symbols"
                )
            } else {
                crate::cli_dispatch!(
                    &Command::GetSabianSymbol {
                        lon_deg: lon,
                        sign,
                        degree,
                        index: None,
                        reference: target,
                    },
                    CommandResult::SabianSymbolResult { symbol } => {
                        if kb {
                            return crate::cli_dispatch!(
                                &Command::GetKnowledgeArticle { slug: symbol.slug, lang: None },
                                CommandResult::KnowledgeArticleResult { article } => print_knowledge_article(&article, json),
                                "Unexpected response fetching Sabian KB article"
                            );
                        }
                        crate::error::print_json_or(json, &symbol, |s| {
                            println!("{} {} ({}/360) — {}", s.sign_glyph, s.label, s.index, s.image_title);
                            println!("Keynote  : {}", s.keyword);
                            println!("KB Slug  : {}", s.slug);
                            println!("Polarity : {} — {}", s.polarity_label, s.polarity_image_title);
                            println!(
                                "Structure: {} • {} • Seq {}/72 • Step {}/5 ({}) • Decan {} ({})",
                                s.hemicycle, s.quarter, s.sequence_number, s.five_fold_step,
                                s.five_fold_phase, s.decan, s.chaldean_face_ruler
                            );
                            println!("Plate    : {} [{}]", s.image_credit, s.image_license);
                            println!("\nInterpretation:\n  {}", s.interpretation);
                            println!("\nConstructive: {}", s.constructive);
                            println!("Shadow      : {}", s.shadow);
                        });
                    },
                    "Unexpected response resolving Sabian Symbol"
                )
            }
        }
        KnowledgeSubcommand::Add {
            title,
            body,
            slug,
            subtitle,
            symbol,
            category,
            tradition,
            tag,
            notes,
            json,
        } => {
            let input = UserKnowledgeArticleInput {
                slug,
                title,
                subtitle,
                symbol,
                category,
                body,
                notes,
                traditions: split_csv_flags(tradition),
                tags: split_csv_flags(tag),
                related_slugs: Vec::new(),
                factoids: Vec::new(),
            };
            crate::cli_dispatch!(
                &Command::UpsertUserKnowledgeArticle { article: input },
                CommandResult::KnowledgeArticleResult { article } => {
                    crate::error::print_json_or(json, &article, |a| {
                        println!("Saved KB entry '{}' ({}) [lenses={}]", a.title, a.slug, a.traditions.join(", "));
                    });
                },
                "Unexpected response adding KB entry"
            )
        }
        KnowledgeSubcommand::Delete { slug, json } => crate::cli_dispatch!(
            &Command::DeleteUserKnowledgeArticle { slug },
            CommandResult::KnowledgeDeleted { slug, deleted } => {
                crate::error::print_json_or(json, &serde_json::json!({ "slug": slug, "deleted": deleted }), |_| {
                    if deleted {
                        println!("Deleted user KB entry '{slug}'.");
                    } else {
                        println!("User KB entry '{slug}' was not found.");
                    }
                });
            },
            "Unexpected response deleting KB entry"
        ),
        KnowledgeSubcommand::FactoidAdd {
            slug,
            tradition,
            term,
            text,
            tag,
            json,
        } => {
            let factoid = KnowledgeFactoidInput {
                id: None,
                tradition,
                term,
                text,
                tags: split_csv_flags(tag),
            };
            crate::cli_dispatch!(
                &Command::AddKnowledgeFactoid { slug, factoid },
                CommandResult::KnowledgeArticleResult { article } => {
                    crate::error::print_json_or(json, &article, |a| {
                        println!("Added factoid to '{}' (total factoids: {}).", a.slug, a.factoids.len());
                    });
                },
                "Unexpected response adding KB factoid"
            )
        }
        KnowledgeSubcommand::FactoidDelete {
            slug,
            factoid_id,
            json,
        } => crate::cli_dispatch!(
            &Command::DeleteKnowledgeFactoid { slug, factoid_id },
            CommandResult::KnowledgeArticleResult { article } => {
                crate::error::print_json_or(json, &article, |a| {
                    println!("Removed factoid from '{}' (remaining: {}).", a.slug, a.factoids.len());
                });
            },
            "Unexpected response deleting KB factoid"
        ),
        KnowledgeSubcommand::Lenses {
            all,
            enable,
            toggle,
            json,
        } => {
            let listed = dispatch_intent_traced(&Command::ListTraditionLenses);
            let CommandResult::TraditionLensesListed { lenses, mut preferences } = listed else {
                return cli_err("Unexpected response listing tradition lenses");
            };

            let explicit_enable = split_csv_flags(enable);
            let updated_prefs = if all.is_some() || !explicit_enable.is_empty() || toggle.is_some() {
                let mut next_show_all = all.unwrap_or(preferences.show_all_lenses);
                let mut next_enabled = if !explicit_enable.is_empty() {
                    next_show_all = all.unwrap_or(false);
                    explicit_enable
                } else if all == Some(true) {
                    lenses.iter().map(|l| l.id.clone()).collect()
                } else {
                    preferences.enabled_lenses.clone()
                };
                if let Some(ref tog_raw) = toggle {
                    let tog = crate::knowledge::normalize_tradition_id(tog_raw);
                    if preferences.show_all_lenses {
                        next_enabled = lenses
                            .iter()
                            .map(|l| l.id.clone())
                            .filter(|id| id != &tog)
                            .collect();
                        next_show_all = false;
                    } else if next_enabled.iter().any(|x| x.eq_ignore_ascii_case(&tog)) {
                        next_enabled.retain(|x| !x.eq_ignore_ascii_case(&tog));
                        next_show_all = false;
                    } else {
                        next_enabled.push(tog);
                    }
                }
                match dispatch_intent_traced(&Command::SetKnowledgeLenses {
                    show_all_lenses: next_show_all,
                    enabled_lenses: next_enabled,
                }) {
                    CommandResult::UiPreferences { preferences: p } => {
                        preferences = p.knowledge_lenses;
                        preferences.clone()
                    }
                    CommandResult::Error { reason } => return cli_err(reason),
                    _ => return cli_err("Unexpected response updating tradition lenses"),
                }
            } else {
                preferences
            };

            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&serde_json::json!({
                        "lenses": lenses,
                        "preferences": updated_prefs,
                    }))
                    .unwrap_or_default()
                );
            } else {
                println!(
                    "=== Tradition Lenses (show_all={}) ===",
                    updated_prefs.show_all_lenses
                );
                for l in &lenses {
                    let active = updated_prefs.show_all_lenses
                        || updated_prefs.enabled_lenses.contains(&l.id);
                    let mark = if active { "*" } else { " " };
                    println!(
                        " [{mark}] {:<14} | {} {:<22} | {} articles, {} factoids",
                        l.id, l.symbol, l.label, l.article_count, l.factoid_count
                    );
                }
            }
            RecoveryResult::Success(())
        }
        KnowledgeSubcommand::Phenomena { jd, body_id, json } => {
            let jd_ut = match parse_flexible_timeline_date(&jd) {
                Ok(v) => v,
                Err(e) => return cli_err(e),
            };
            crate::cli_dispatch!(
                &Command::GetPlanetaryPhenomena {
                    jd_ut,
                    body_id,
                    body_ids: Vec::new(),
                    lat: None,
                    lon: None,
                },
                CommandResult::PlanetaryPhenomenaResult { items, .. } => {
                    crate::error::print_json_or(json, &items, |list| {
                        println!("=== Laminar One Physical & Seasonal Telemetry (JD {:.4}) ===", jd_ut);
                        for p in list {
                            println!(
                                "  {:<9} | mag {:>5.2} | illum {:>5.1}% | {} | {}",
                                p.name, p.visual_magnitude, p.illuminated_fraction * 100.0,
                                p.apsis_status, p.season_summary
                            );
                        }
                    });
                },
                "Unexpected response computing planetary phenomena"
            )
        }
        KnowledgeSubcommand::Books { json } => crate::cli_dispatch!(
            &Command::ListLibraryBooks,
            CommandResult::LibraryBooksListed { books } => {
                crate::error::print_json_or(json, &books, |list| {
                    println!("=== PARABOLA Public-Domain Classical Library ===");
                    for b in list {
                        let tag = if b.bundled_locally { "BUNDLED" } else { "CATALOG" };
                        println!(
                            "  {:<32} | {:<7} | {:<20} | {} ({}) — {}",
                            b.id, tag, b.tradition, b.author, b.original_year, b.title
                        );
                    }
                });
            },
            "Unexpected response listing library books"
        ),
        KnowledgeSubcommand::BookExport {
            book_id,
            format,
            out,
            json,
        } => crate::cli_dispatch!(
            &Command::ExportLibraryBook {
                book_id,
                format,
                out_path: out,
            },
            CommandResult::LibraryBookExported { export } => {
                crate::error::print_json_or(json, &export, |ex| {
                    println!("Exported '{}' as {} ({} bytes) -> {}", ex.book.title, ex.format, ex.size_bytes, ex.path);
                });
            },
            "Unexpected response exporting library book"
        ),
        KnowledgeSubcommand::BookOpen { book_id, format } => {
            let books = crate::knowledge::list_library_books();
            let Some(meta) = books
                .into_iter()
                .find(|b| b.id.eq_ignore_ascii_case(book_id.trim()))
            else {
                return cli_err(format!("Unknown classical library book '{book_id}'"));
            };
            if !meta.bundled_locally {
                return match crate::cli::open_in_os_viewer(&meta.source_url) {
                    Ok(()) => {
                        println!("Opened archival URL: {}", meta.source_url);
                        RecoveryResult::Success(())
                    }
                    Err(e) => cli_err(e),
                };
            }
            let fmt_order: Vec<&str> = match format.trim().to_ascii_lowercase().as_str() {
                "auto" => {
                    if cfg!(target_os = "macos") || linux_has_epub_reader() {
                        vec!["epub", "html", "pdf"]
                    } else {
                        vec!["html", "pdf"]
                    }
                }
                "epub" => vec!["epub"],
                "pdf" => vec!["pdf"],
                "html" | "htm" => vec!["html"],
                other => {
                    return cli_err(format!(
                        "Unsupported --format '{other}' (expected auto, epub, pdf, or html)"
                    ));
                }
            };
            let mut last_err = String::new();
            for fmt in fmt_order {
                match dispatch_intent_traced(&Command::ExportLibraryBook {
                    book_id: meta.id.clone(),
                    format: fmt.to_string(),
                    out_path: None,
                }) {
                    CommandResult::LibraryBookExported { export } => {
                        match crate::cli::open_in_os_viewer(&export.path) {
                            Ok(()) => {
                                println!(
                                    "Opened '{}' in system viewer ({}) -> {}",
                                    export.book.title, export.format, export.path
                                );
                                return RecoveryResult::Success(());
                            }
                            Err(err) => last_err = err,
                        }
                    }
                    CommandResult::Error { reason } => last_err = reason,
                    _ => last_err = "Unexpected export response".to_string(),
                }
            }
            cli_err(if last_err.is_empty() {
                format!("No system viewer available to open '{}'", meta.title)
            } else {
                last_err
            })
        }
        KnowledgeSubcommand::Read {
            book_id,
            offset,
            max_chars,
            search,
            json,
        } => crate::cli_dispatch!(
            &Command::ReadLibraryBook {
                book_id,
                offset_chars: offset,
                max_chars,
                search,
            },
            CommandResult::LibraryBookExcerpt { excerpt } => {
                crate::error::print_json_or(json, &excerpt, |ex| {
                    println!(
                        "=== {} ({}) [{}/{} chars] ===",
                        ex.book.title, ex.book.author, ex.offset_chars, ex.total_chars
                    );
                    if !ex.matches.is_empty() {
                        println!("\nSearch matches ({}):", ex.matches.len());
                        for m in &ex.matches {
                            println!("  @{}: {}", m.offset_chars, m.snippet);
                        }
                    }
                    println!("\n{}", ex.text);
                });
            },
            "Unexpected response reading library book"
        ),
    }
}

fn linux_has_epub_reader() -> bool {
    if !cfg!(target_os = "linux") {
        return false;
    }
    let Ok(out) = std::process::Command::new("xdg-mime")
        .args(["query", "default", "application/epub+zip"])
        .output()
    else {
        return false;
    };
    if !out.status.success() {
        return false;
    }
    let desktop = String::from_utf8_lossy(&out.stdout).trim().to_ascii_lowercase();
    if desktop.is_empty() {
        return false;
    }
    !["file-roller", "ark", "engrampa", "xarchiver", "peazip", "lxqt-archiver", "squeeze", "fileroller"]
        .iter()
        .any(|arch| desktop.contains(arch))
}
