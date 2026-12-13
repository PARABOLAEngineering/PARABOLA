use std::sync::Arc;
use tokio::time::{sleep, Duration, Instant};
use log::{info, debug};
use tokio::sync::broadcast::Sender;
use parabola::intent::Event;
use parabola::notifications::{
    evaluate_notification_bus, load_notification_preferences, mark_notifications_delivered,
};
use crate::now_engine::NowEngine;

pub struct Scheduler {
    now_engine: Arc<NowEngine>,
    event_sender: Sender<Event>,
}

impl Scheduler {
    pub fn new(now_engine: Arc<NowEngine>, event_sender: Sender<Event>) -> Self {
        Self {
            now_engine,
            event_sender,
        }
    }

    pub async fn start(self) {
        info!("Scheduler started. Interval: 60 seconds.");
        let mut last_notify_check: Option<Instant> = None;
        loop {
            // Update the cache
            self.now_engine.update().await;

            // Broadcast event
            let timestamp = chrono::Utc::now().timestamp();
            if let Err(e) = self.event_sender.send(Event::CurrentSkyUpdated { timestamp }) {
                debug!("Scheduler failed to broadcast event (no active subscribers): {}", e);
            }

            // Periodically evaluate notification bus alerts (skips quietly if vault is locked/disabled)
            let prefs = load_notification_preferences();
            let check_secs = (prefs.check_interval_minutes.max(1) as u64) * 60;
            let should_check = prefs.enabled
                && last_notify_check
                    .map(|t| t.elapsed() >= Duration::from_secs(check_secs))
                    .unwrap_or(true);
            if should_check {
                last_notify_check = Some(Instant::now());
                if let Ok(snap) = evaluate_notification_bus(None)
                    && !snap.due_now.is_empty()
                {
                    let mut delivered_ids = Vec::new();
                    for alert in snap.due_now {
                        delivered_ids.push(alert.id.clone());
                        let _ = self.event_sender.send(Event::NotificationAlertDue {
                            alert_id: alert.id,
                            title: alert.title,
                            body: alert.body,
                            deep_link_uri: alert.deep_link_uri,
                        });
                    }
                    let _ = mark_notifications_delivered(&delivered_ids);
                }
            }

            // Sleep until next check (for Phase 3, standard 1-minute interval)
            sleep(Duration::from_secs(60)).await;
        }
    }
}
