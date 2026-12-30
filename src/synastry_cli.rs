//! CLI subcommand for the Synastry suite: `parabola synastry`.
//!
//! Reads a pair of charts the way relationship astrology does — overlay
//! synastry, the scored verdict, sign bonds, the classic luminary checks, and
//! optionally the composite and Davison charts — through the intent bus, so
//! scripts, voice and the GUI all drive the same core.

use clap::Args;

use crate::error::{RecoveryResult, cli_err, print_json_or};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::synastry_suite::{
    SynastryOptions, SynastrySuiteReport, synastry_suite_in_case,
};

#[derive(Args)]
pub struct SynastryArgs {
    /// Person A by name; omit (or "me") for your own chart.
    pub person_a: Option<String>,
    /// Person B by name.
    pub person_b: Option<String>,
    /// Run inside a saved case instead: pick charts by index or label.
    #[arg(long)]
    pub case: Option<String>,
    /// Chart A inside --case: index or label.
    #[arg(long)]
    pub a: Option<String>,
    /// Chart B inside --case: index or label.
    #[arg(long)]
    pub b: Option<String>,
    /// Skip the composite chart.
    #[arg(long)]
    pub no_composite: bool,
    /// Also cast the Davison chart at the midpoint of time and place.
    #[arg(long)]
    pub davison: bool,
    /// Print the full report as JSON.
    #[arg(long)]
    pub json: bool,
}

pub fn handle_synastry_cli(args: SynastryArgs) -> RecoveryResult<()> {
    let options = SynastryOptions {
        composite: !args.no_composite,
        davison: args.davison,
    };

    // Case mode: two charts inside one saved case.
    if let Some(case_id) = args.case.as_deref() {
        let a = args.a.clone().unwrap_or_else(|| "0".into());
        let b = args.b.clone().unwrap_or_else(|| "1".into());
        let root = crate::cases::resolve_vault_cases_dir();
        let case = crate::cases::get_case_in_dir(&root, case_id)
            .ok_or_else(|| format!("No case with id '{case_id}'."));
        let case = match case {
            Ok(c) => c,
            Err(e) => return cli_err(e),
        };
        return match synastry_suite_in_case(&case, &a, &b, &options) {
            Ok(suite) => {
                print_json_or(args.json, &suite, |s| print_report(s));
                RecoveryResult::Success(())
            }
            Err(e) => cli_err(e),
        };
    }

    // Name mode: ride the intent bus, like the GUI and voice do.
    // One name given means "me with <name>"; two names is the pair.
    let (person_a, person_b) = match (args.person_a.clone(), args.person_b.clone()) {
        (Some(a), Some(b)) => (Some(a), b),
        (None, Some(b)) => (None, b),
        (Some(a), None) => (None, a),
        (None, None) => {
            return cli_err("Synastry needs a person: parabola synastry \"Ana\" \"Ben\"")
        }
    };
    match dispatch_intent_traced(&Command::GetSynastrySuite {
        person_a,
        person_b: Some(person_b),
        chart_a: None,
        chart_b: None,
        composite: options.composite,
        davison: options.davison,
    }) {
        CommandResult::SynastrySuite { suite } => {
            print_json_or(args.json, &suite, |s| print_report(s));
            RecoveryResult::Success(())
        }
        CommandResult::Error { reason } => cli_err(reason),
        other => cli_err(format!("Expected CommandResult::SynastrySuite, got {other:?}")),
    }
}

fn print_report(s: &SynastrySuiteReport) {
    println!(
        "\n=== SYNASTRY: {} × {} ===",
        s.name_a, s.name_b
    );
    let c = &s.compatibility;
    println!(
        "Verdict: {}/100 — {}",
        c.score, c.verdict
    );
    if !c.strengths.is_empty() {
        println!("Strengths:");
        for line in &c.strengths {
            println!("  + {line}");
        }
    }
    if !c.challenges.is_empty() {
        println!("Challenges:");
        for line in &c.challenges {
            println!("  - {line}");
        }
    }
    if let Some(a) = &c.ashtakoota {
        println!(
            "Vedic guna milan: {}/{} points{}{}",
            a.total_points,
            a.max_points,
            if a.nadi_dosha && !a.nadi_cancelled {
                " — Nadi dosha present"
            } else {
                ""
            },
            if a.bhakoot_dosha && !a.bhakoot_cancelled {
                " — Bhakoot dosha present"
            } else {
                ""
            },
        );
    }

    if !s.luminary_checks.is_empty() {
        println!("Classic checks:");
        for chk in &s.luminary_checks {
            println!("  * {} — {}", chk.description, chk.meaning);
        }
    }
    if !s.sign_bonds.is_empty() {
        println!("Sign bonds (counting signs apart):");
        for bond in &s.sign_bonds {
            println!("  * {} — {} ({} apart)", bond.body, bond.kind, bond.signs_apart);
        }
    }

    if !s.comparison.cross_aspects.is_empty() {
        println!("Overlay contacts (tightest first):");
        for asp in s.comparison.cross_aspects.iter().take(12) {
            println!(
                "  {} {:<12} {}  (orb {:.1}°){}",
                asp.body_a,
                asp.aspect_name,
                asp.body_b,
                asp.orb_deg,
                if asp.certain { "" } else { " [time-dependent]" }
            );
        }
    }

    if let Some(comp) = &s.composite {
        println!(
            "Composite: Asc {:.1}° MC {:.1}°, mid-time JD {:.4}, mid-place lat {:.2} lon {:.2}",
            comp.asc, comp.mc, comp.jd_ut, comp.lat, comp.lon
        );
        if let Some(r) = &s.composite_reading {
            if !r.element_note.is_empty() {
                println!("  {}", r.element_note);
            }
            for asp in r.aspects.iter().take(8) {
                println!(
                    "  {} {:<12} {}  (orb {:.1}°)",
                    asp.body_a, asp.aspect_name, asp.body_b, asp.orb_deg
                );
            }
        }
    }
    if let Some(dav) = &s.davison {
        println!(
            "Davison chart: cast for JD {:.4} at lat {:.2}, lon {:.2}",
            dav.jd_ut, dav.lat, dav.lon
        );
    }
    if !s.notes.is_empty() {
        println!("Notes:");
        for n in &s.notes {
            println!("  ! {n}");
        }
    }
}