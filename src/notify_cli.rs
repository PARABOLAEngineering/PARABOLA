//! CLI subcommands for PARABOLA's cross-platform Notification Bus (`parabola notify ...`).
//! Routes every action through the Aphelion Intent Bus.

use clap::{Args, Subcommand};

use crate::error::{RecoveryResult, cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::notifications::NotificationPreferences;

#[derive(Args, Debug, Clone)]
pub struct NotifyArgs {
    #[command(subcommand)]
    pub action: NotifySubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum NotifySubcommand {
    /// Evaluate due & upcoming alerts across investigator + opted-in charts
    Status {
        #[arg(long)]
        jd: Option<f64>,
        #[arg(long)]
        json: bool,
    },
    /// Evaluate notifications and optionally mark due alerts as delivered
    Check {
        #[arg(long)]
        jd: Option<f64>,
        #[arg(long)]
        mark_delivered: bool,
        /// Post due alerts as native OS notifications (and mark the posted
        /// ones delivered), like the GUI does; suits cron / systemd timers /
        /// Task Scheduler for headless use
        #[arg(long)]
        notify: bool,
        #[arg(long)]
        json: bool,
    },
    /// View or update notification bus preferences
    Prefs {
        #[arg(long)]
        enabled: Option<bool>,
        #[arg(long)]
        investigator_alerts: Option<bool>,
        #[arg(long)]
        lead_days: Option<u32>,
        #[arg(long)]
        horizon_days: Option<u32>,
        #[arg(long)]
        interval_minutes: Option<u32>,
        #[arg(long)]
        lunations: Option<bool>,
        #[arg(long)]
        eclipses: Option<bool>,
        #[arg(long)]
        transits: Option<bool>,
        #[arg(long)]
        returns: Option<bool>,
        #[arg(long)]
        zr: Option<bool>,
        #[arg(long)]
        dashas: Option<bool>,
        #[arg(long)]
        dasha_system: Option<String>,
        #[arg(long)]
        dasha_level: Option<u8>,
        #[arg(long)]
        dasha_year_basis: Option<String>,
        #[arg(long)]
        stations: Option<bool>,
        #[arg(long)]
        watches: Option<bool>,
        /// Comma-separated ZR lot indices (0=Fortune, 1=Spirit, 2=Eros, ...)
        #[arg(long)]
        zr_lots: Option<String>,
        #[arg(long)]
        quiet_hours: Option<bool>,
        #[arg(long)]
        quiet_start: Option<u8>,
        #[arg(long)]
        quiet_end: Option<u8>,
        #[arg(long)]
        json: bool,
    },
    /// Opt out of automatic investigator personal transit/lunation alerts
    OptOutSelf {
        #[arg(long)]
        json: bool,
    },
    /// Re-enable automatic investigator personal transit/lunation alerts
    OptInSelf {
        #[arg(long)]
        json: bool,
    },
    /// Opt IN a specific chart (e.g. a client or friend chart) for advance alerts
    Subscribe {
        case_id: String,
        chart_id: String,
        #[arg(long)]
        lead_days: Option<u32>,
        #[arg(long)]
        json: bool,
    },
    /// Unsubscribe / opt OUT a specific chart from alerts
    Unsubscribe {
        case_id: String,
        chart_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Dismiss an alert permanently
    Dismiss {
        alert_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Snooze an alert for N hours
    Snooze {
        alert_id: String,
        #[arg(long, default_value_t = 24)]
        hours: u32,
        #[arg(long)]
        json: bool,
    },
}

fn print_prefs(prefs: &NotificationPreferences, json: bool) {
    if json {
        println!(
            "{}",
            serde_json::to_string_pretty(prefs).unwrap_or_default()
        );
    } else {
        println!("=== PARABOLA Notification Bus Preferences ===");
        println!("Enabled:            {}", prefs.enabled);
        println!("Self auto-alerts:   {}", prefs.investigator_alerts_enabled);
        println!(
            "Lead / Horizon:     {}d advance / {}d lookahead ({}m interval)",
            prefs.default_lead_days, prefs.horizon_days, prefs.check_interval_minutes
        );
        println!(
            "Categories:         lunations={} eclipses={} transits={} returns={} zr={} dashas={} stations={} watches={}",
            prefs.categories.lunations,
            prefs.categories.eclipses,
            prefs.categories.major_transits,
            prefs.categories.lifecycle_returns,
            prefs.categories.zr_shifts,
            prefs.categories.dasha_shifts,
            prefs.categories.stations,
            prefs.categories.custom_watches,
        );
        println!("ZR Lots:            {:?}", prefs.zr_lots);
        println!(
            "Dasha Alerts:       system={} depth=L1..L{} year_basis={}",
            prefs.dasha_system, prefs.dasha_min_level, prefs.dasha_year_basis
        );
        println!(
            "Quiet Hours:        {} ({}:00 -> {}:00)",
            prefs.quiet_hours_enabled, prefs.quiet_start_hour, prefs.quiet_end_hour
        );
    }
}

fn eval_and_print(
    jd: Option<f64>,
    mark_delivered: bool,
    notify: bool,
    json: bool,
) -> RecoveryResult<()> {
    match dispatch_intent_traced(&Command::EvaluateNotificationBus {
        reference_jd_ut: jd,
    }) {
        CommandResult::NotificationBusSnapshot { snapshot } => {
            let mut delivered: Vec<String> = Vec::new();
            if notify && snapshot.preferences.enabled {
                for a in snapshot.due_now.iter().filter(|a| !a.dismissed && !a.delivered) {
                    let link = (!a.deep_link_uri.is_empty()).then_some(a.deep_link_uri.as_str());
                    if crate::os_notify::post(&a.title, &a.body, link) {
                        delivered.push(a.id.clone());
                    }
                }
            }
            if mark_delivered {
                for a in &snapshot.due_now {
                    if !delivered.contains(&a.id) {
                        delivered.push(a.id.clone());
                    }
                }
            }
            if !delivered.is_empty() {
                let _ = dispatch_intent_traced(&Command::MarkNotificationsDelivered {
                    ids: delivered,
                });
            }
            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&snapshot).unwrap_or_default()
                );
            } else {
                println!(
                    "=== PARABOLA Notification Bus ({}) ===",
                    snapshot.evaluated_utc
                );
                println!(
                    "Monitored charts: {} ({} total in vault), {} due now, {} total upcoming alerts",
                    snapshot.monitored_charts.iter().filter(|m| m.alerts_enabled).count(),
                    snapshot.monitored_charts.len(),
                    snapshot.due_now.len(),
                    snapshot.alerts.len()
                );
                if !snapshot.due_now.is_empty() {
                    println!("\nDue Now:");
                    for a in &snapshot.due_now {
                        println!(
                            "  [{} | {} | {}d] {} -> {}",
                            a.audience, a.category, a.days_until, a.title, a.body
                        );
                    }
                }
                if !snapshot.upcoming_schedule.is_empty() {
                    println!("\nUpcoming Scheduled:");
                    for a in snapshot.upcoming_schedule.iter().take(15) {
                        println!(
                            "  [{} | {} | {}d] {} ({}) -> {}",
                            a.audience, a.category, a.days_until, a.title, a.event_utc, a.body
                        );
                    }
                }
            }
            RecoveryResult::Success(())
        }
        CommandResult::Error { reason } => cli_err(reason),
        _ => cli_err("Unexpected notification bus response"),
    }
}

fn update_investigator_opt_in(enabled: bool, json: bool) -> RecoveryResult<()> {
    let mut prefs = match dispatch_intent_traced(&Command::GetNotificationPreferences) {
        CommandResult::NotificationPreferences { preferences } => preferences,
        _ => NotificationPreferences::default(),
    };
    prefs.investigator_alerts_enabled = enabled;
    match dispatch_intent_traced(&Command::UpdateNotificationPreferences { preferences: prefs }) {
        CommandResult::NotificationPreferences { preferences } => {
            print_prefs(&preferences, json);
            RecoveryResult::Success(())
        }
        CommandResult::Error { reason } => cli_err(reason),
        _ => cli_err("Unexpected preferences update response"),
    }
}

pub fn handle_notify_cli(args: NotifyArgs) -> RecoveryResult<()> {
    match args.action {
        NotifySubcommand::Status { jd, json } => eval_and_print(jd, false, false, json),
        NotifySubcommand::Check {
            jd,
            mark_delivered,
            notify,
            json,
        } => eval_and_print(jd, mark_delivered, notify, json),
        NotifySubcommand::Prefs {
            enabled,
            investigator_alerts,
            lead_days,
            horizon_days,
            interval_minutes,
            lunations,
            eclipses,
            transits,
            returns,
            zr,
            dashas,
            dasha_system,
            dasha_level,
            dasha_year_basis,
            stations,
            watches,
            zr_lots,
            quiet_hours,
            quiet_start,
            quiet_end,
            json,
        } => {
            let mut prefs = match dispatch_intent_traced(&Command::GetNotificationPreferences) {
                CommandResult::NotificationPreferences { preferences } => preferences,
                CommandResult::Error { reason } => return cli_err(reason),
                _ => return cli_err("Unexpected notification preferences response"),
            };
            let any_change = enabled.is_some()
                || investigator_alerts.is_some()
                || lead_days.is_some()
                || horizon_days.is_some()
                || interval_minutes.is_some()
                || lunations.is_some()
                || eclipses.is_some()
                || transits.is_some()
                || returns.is_some()
                || zr.is_some()
                || dashas.is_some()
                || dasha_system.is_some()
                || dasha_level.is_some()
                || dasha_year_basis.is_some()
                || stations.is_some()
                || watches.is_some()
                || zr_lots.is_some()
                || quiet_hours.is_some()
                || quiet_start.is_some()
                || quiet_end.is_some();

            if !any_change {
                print_prefs(&prefs, json);
                return RecoveryResult::Success(());
            }

            if let Some(v) = enabled {
                prefs.enabled = v;
            }
            if let Some(v) = investigator_alerts {
                prefs.investigator_alerts_enabled = v;
            }
            if let Some(v) = lead_days {
                prefs.default_lead_days = v;
            }
            if let Some(v) = horizon_days {
                prefs.horizon_days = v;
            }
            if let Some(v) = interval_minutes {
                prefs.check_interval_minutes = v;
            }
            if let Some(v) = lunations {
                prefs.categories.lunations = v;
            }
            if let Some(v) = eclipses {
                prefs.categories.eclipses = v;
            }
            if let Some(v) = transits {
                prefs.categories.major_transits = v;
            }
            if let Some(v) = returns {
                prefs.categories.lifecycle_returns = v;
            }
            if let Some(v) = zr {
                prefs.categories.zr_shifts = v;
            }
            if let Some(v) = dashas {
                prefs.categories.dasha_shifts = v;
            }
            if let Some(v) = dasha_system {
                prefs.dasha_system = v;
            }
            if let Some(v) = dasha_level {
                prefs.dasha_min_level = v;
            }
            if let Some(v) = dasha_year_basis {
                prefs.dasha_year_basis = v;
            }
            if let Some(v) = stations {
                prefs.categories.stations = v;
            }
            if let Some(v) = watches {
                prefs.categories.custom_watches = v;
            }
            if let Some(lots_csv) = zr_lots {
                prefs.zr_lots = lots_csv
                    .split(',')
                    .filter_map(|s| s.trim().parse::<u8>().ok())
                    .collect();
            }
            if let Some(v) = quiet_hours {
                prefs.quiet_hours_enabled = v;
            }
            if let Some(v) = quiet_start {
                prefs.quiet_start_hour = v;
            }
            if let Some(v) = quiet_end {
                prefs.quiet_end_hour = v;
            }

            match dispatch_intent_traced(&Command::UpdateNotificationPreferences { preferences: prefs })
            {
                CommandResult::NotificationPreferences { preferences } => {
                    print_prefs(&preferences, json);
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected update preferences response"),
            }
        }
        NotifySubcommand::OptOutSelf { json } => update_investigator_opt_in(false, json),
        NotifySubcommand::OptInSelf { json } => update_investigator_opt_in(true, json),
        NotifySubcommand::Subscribe {
            case_id,
            chart_id,
            lead_days,
            json,
        } => match dispatch_intent_traced(&Command::SetChartAlertSubscription {
            case_id,
            chart_id,
            enabled: true,
            lead_days,
        }) {
            CommandResult::NotificationPreferences { preferences } => {
                print_prefs(&preferences, json);
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected subscribe response"),
        },
        NotifySubcommand::Unsubscribe {
            case_id,
            chart_id,
            json,
        } => match dispatch_intent_traced(&Command::SetChartAlertSubscription {
            case_id,
            chart_id,
            enabled: false,
            lead_days: None,
        }) {
            CommandResult::NotificationPreferences { preferences } => {
                print_prefs(&preferences, json);
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected unsubscribe response"),
        },
        NotifySubcommand::Dismiss { alert_id, json } => {
            match dispatch_intent_traced(&Command::DismissNotification { alert_id }) {
                CommandResult::Success { message } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&serde_json::json!({"message": message}))
                                .unwrap_or_default()
                        );
                    } else {
                        println!("{message}");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected dismiss response"),
            }
        }
        NotifySubcommand::Snooze {
            alert_id,
            hours,
            json,
        } => match dispatch_intent_traced(&Command::SnoozeNotification { alert_id, hours }) {
            CommandResult::Success { message } => {
                if json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&serde_json::json!({"message": message}))
                            .unwrap_or_default()
                    );
                } else {
                    println!("{message}");
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected snooze response"),
        },
    }
}
