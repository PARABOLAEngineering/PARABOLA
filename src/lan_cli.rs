//! CLI subcommands for Authenticated LAN WebSocket Server, Unlimited Device
//! Pairing, Remote Document Open & Bidirectional Vault Sync (`parabola lan ...`).

use std::io::Read;
use std::net::UdpSocket;
use std::path::Path;
use std::time::Duration;

use clap::{Args, Subcommand};

use crate::cases::get_case;
use crate::codec::encode_base64_standard;
use crate::error::{RecoveryResult, io_err as cli_err};
use crate::intent::{Command, CommandResult, dispatch_intent_traced};
use crate::lan_sync::{
    LAN_DEFAULT_WS_PORT, LanDocumentHandoff, open_pairing_session_in_root,
    spawn_lan_ws_server_in_root, ws_client_pair_in_root, ws_client_send_document_in_root,
    ws_client_two_way_sync_in_root,
};
use crate::ui_theme::resolve_vault_root_dir;

#[derive(Args, Debug, Clone)]
pub struct LanArgs {
    #[command(subcommand)]
    pub action: LanSubcommand,
}

#[derive(Subcommand, Debug, Clone)]
pub enum LanSubcommand {
    /// Show this device's LAN sync identity, listen port, and all paired instances
    Status {
        #[arg(long)]
        json: bool,
    },
    /// Configure device display name, default WebSocket port, or desktop auto-start
    Config {
        #[arg(long)]
        name: Option<String>,
        #[arg(long)]
        port: Option<u16>,
        #[arg(long)]
        auto_start: Option<bool>,
        #[arg(long)]
        json: bool,
    },
    /// Start the authenticated LAN WebSocket server (`/parabola-sync`)
    Serve {
        /// Bind address (defaults to 0.0.0.0:<port>)
        #[arg(long)]
        bind: Option<String>,
        /// Listen port override (defaults to configured port / 47470)
        #[arg(long)]
        port: Option<u16>,
        /// Immediately open an intentional single-use pairing session and print QR/URI
        #[arg(long)]
        open_pairing: bool,
        /// Pairing window TTL in seconds
        #[arg(long, default_value_t = 120)]
        ttl: u64,
        /// Optional duration in seconds before clean shutdown (omit to run until stdin EOF / Ctrl+C)
        #[arg(long)]
        duration_secs: Option<u64>,
        #[arg(long)]
        json: bool,
    },
    /// Open a short-lived intentional pairing session (generates code, QR, and `parabola-pair://v1` URI)
    PairOpen {
        #[arg(long)]
        ws_url: Option<String>,
        #[arg(long, default_value_t = 120)]
        ttl: u64,
        #[arg(long)]
        json: bool,
    },
    /// Pair this PARABOLA instance as a client to a desktop host using its `parabola-pair://v1` URI
    Pair {
        uri: String,
        #[arg(long)]
        json: bool,
    },
    /// List all paired PARABOLA instances (no arbitrary peer limit)
    Peers {
        #[arg(long)]
        json: bool,
    },
    /// Update permissions or WebSocket URL for a paired peer
    Permissions {
        peer_id: String,
        #[arg(long)]
        allow_open_remote: Option<bool>,
        #[arg(long)]
        allow_receive_documents: Option<bool>,
        #[arg(long)]
        allow_vault_sync: Option<bool>,
        #[arg(long)]
        ws_url: Option<String>,
        #[arg(long)]
        json: bool,
    },
    /// Independently revoke a paired peer without disturbing other paired devices
    Revoke {
        peer_id: String,
        #[arg(long)]
        json: bool,
    },
    /// Send a chart, `.pcalc.json` calculation, or exported file to a paired peer (with optional remote open)
    Send {
        #[arg(long)]
        peer: String,
        #[arg(long)]
        ws_url: Option<String>,
        /// Handoff kind: chart_handoff | calculation_handoff | exported_file
        #[arg(long, default_value = "exported_file")]
        kind: String,
        #[arg(long)]
        case: Option<String>,
        #[arg(long)]
        item: Option<String>,
        #[arg(long, short = 'f')]
        file: Option<String>,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        open_immediately: bool,
        #[arg(long)]
        json: bool,
    },
    /// Perform encrypted two-way Vault sync with a paired PARABOLA instance
    Sync {
        #[arg(long)]
        peer: String,
        #[arg(long)]
        ws_url: Option<String>,
        #[arg(long)]
        json: bool,
    },
}

fn detect_lan_ip() -> String {
    if let Ok(sock) = UdpSocket::bind("0.0.0.0:0")
        && sock.connect("8.8.8.8:80").is_ok()
        && let Ok(addr) = sock.local_addr()
    {
        return addr.ip().to_string();
    }
    "127.0.0.1".to_string()
}

fn print_qr_ascii(rows: &[String]) {
    for row in rows {
        let line: String = row
            .chars()
            .map(|c| if c == '1' || c == '#' { "██" } else { "  " })
            .collect();
        println!("{line}");
    }
}

pub fn handle_lan_cli(args: LanArgs) -> RecoveryResult<()> {
    match args.action {
        LanSubcommand::Status { json } => match dispatch_intent_traced(&Command::LanGetStatus) {
            CommandResult::LanStatus { status } => {
                if json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&status).unwrap_or_default()
                    );
                } else {
                    println!("=== PARABOLA LAN Sync Status ===");
                    println!("Device:       {} ({})", status.device_name, status.device_id);
                    println!("Platform:     {}", status.platform);
                    println!("Listen port:  {} (auto_start={})", status.listen_port, status.auto_start_on_desktop);
                    println!("Pairing open: {}", status.pairing_window_open);
                    println!("Paired peers: {} (unlimited supported)", status.peer_count);
                    for p in &status.peers {
                        println!(
                            "  - {} [{}] fp={} open_remote={} recv={} sync={}",
                            p.device_name,
                            p.peer_id,
                            p.fingerprint,
                            p.allow_open_remote,
                            p.allow_receive_documents,
                            p.allow_vault_sync
                        );
                    }
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected LanGetStatus response"),
        },
        LanSubcommand::Config {
            name,
            port,
            auto_start,
            json,
        } => {
            match dispatch_intent_traced(&Command::LanSetDeviceConfig {
                device_name: name,
                listen_port: port,
                auto_start_on_desktop: auto_start,
            }) {
                CommandResult::LanStatus { status } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&status).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Updated LAN config: name='{}', port={}, auto_start={}",
                            status.device_name, status.listen_port, status.auto_start_on_desktop
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected LanSetDeviceConfig response"),
            }
        }
        LanSubcommand::Serve {
            bind,
            port,
            open_pairing,
            ttl,
            duration_secs,
            json,
        } => {
            let root = resolve_vault_root_dir();
            let eff_port = port.unwrap_or(LAN_DEFAULT_WS_PORT);
            let bind_addr = bind.unwrap_or_else(|| format!("0.0.0.0:{eff_port}"));
            let handle = match spawn_lan_ws_server_in_root(root.clone(), &bind_addr) {
                Ok(h) => h,
                Err(e) => return cli_err(e),
            };
            let actual_port = handle
                .local_addr
                .rsplit(':')
                .next()
                .and_then(|s| s.parse::<u16>().ok())
                .unwrap_or(eff_port);
            let lan_ip = detect_lan_ip();
            let advertised_ws = if bind_addr.starts_with("127.0.0.1") {
                handle.ws_url.clone()
            } else {
                format!("ws://{lan_ip}:{actual_port}/parabola-sync")
            };
            let offer = if open_pairing {
                match open_pairing_session_in_root(&root, Some(&advertised_ws), Some(ttl)) {
                    Ok(o) => Some(o),
                    Err(e) => {
                        handle.stop();
                        return cli_err(e);
                    }
                }
            } else {
                None
            };
            if json {
                println!(
                    "{}",
                    serde_json::to_string_pretty(&serde_json::json!({
                        "localAddr": handle.local_addr,
                        "wsUrl": advertised_ws,
                        "pairingOffer": offer,
                    }))
                    .unwrap_or_default()
                );
            } else {
                println!("PARABOLA LAN WebSocket server listening on {}", handle.local_addr);
                println!("Advertised endpoint: {advertised_ws}");
                if let Some(o) = &offer {
                    println!("\n=== Intentional Pairing Window Open (TTL {ttl}s) ===");
                    println!("Code: {}", o.code);
                    println!("URI:  {}", o.pair_uri);
                    if let Some(qr) = &o.qr_matrix {
                        print_qr_ascii(&qr.rows);
                    }
                }
                if duration_secs.is_none() {
                    println!("Serving... close stdin / press Ctrl+D or Ctrl+C to stop.");
                }
            }

            if let Some(secs) = duration_secs {
                std::thread::sleep(Duration::from_secs(secs));
            } else {
                let mut buf = [0u8; 64];
                while std::io::stdin().read(&mut buf).unwrap_or(0) > 0 {}
            }
            handle.stop();
            RecoveryResult::Success(())
        }
        LanSubcommand::PairOpen { ws_url, ttl, json } => {
            match dispatch_intent_traced(&Command::LanOpenPairingSession {
                ws_url,
                ttl_secs: Some(ttl),
            }) {
                CommandResult::LanPairingSessionOpened { offer } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&offer).unwrap_or_default()
                        );
                    } else {
                        println!("Pairing Session ID: {}", offer.session_id);
                        println!("Pairing Code:       {}", offer.code);
                        println!("Pair URI:           {}", offer.pair_uri);
                        println!("Expires UTC:        {}", offer.expires_utc);
                        if let Some(qr) = &offer.qr_matrix {
                            print_qr_ascii(&qr.rows);
                        }
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected LanOpenPairingSession response"),
            }
        }
        LanSubcommand::Pair { uri, json } => {
            let root = resolve_vault_root_dir();
            match ws_client_pair_in_root(&root, &uri) {
                Ok(peer) => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&peer).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Paired with '{}' ({}) fp={} ws={:?}",
                            peer.device_name, peer.peer_id, peer.fingerprint, peer.ws_url
                        );
                    }
                    RecoveryResult::Success(())
                }
                Err(e) => cli_err(e),
            }
        }
        LanSubcommand::Peers { json } => match dispatch_intent_traced(&Command::LanListPeers) {
            CommandResult::LanPeersList { peers } => {
                if json {
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&peers).unwrap_or_default()
                    );
                } else {
                    println!("Paired PARABOLA instances ({}):", peers.len());
                    for p in &peers {
                        println!(
                            "  - {} [{}] platform={} fp={} ws={:?}",
                            p.device_name, p.peer_id, p.platform, p.fingerprint, p.ws_url
                        );
                    }
                }
                RecoveryResult::Success(())
            }
            CommandResult::Error { reason } => cli_err(reason),
            _ => cli_err("Unexpected LanListPeers response"),
        },
        LanSubcommand::Permissions {
            peer_id,
            allow_open_remote,
            allow_receive_documents,
            allow_vault_sync,
            ws_url,
            json,
        } => {
            match dispatch_intent_traced(&Command::LanUpdatePeerPermissions {
                peer_id,
                allow_open_remote,
                allow_receive_documents,
                allow_vault_sync,
                ws_url,
            }) {
                CommandResult::LanPeerUpdated { peer } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&peer).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Updated peer '{}': open_remote={}, recv={}, sync={}, ws={:?}",
                            peer.device_name,
                            peer.allow_open_remote,
                            peer.allow_receive_documents,
                            peer.allow_vault_sync,
                            peer.ws_url
                        );
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected LanUpdatePeerPermissions response"),
            }
        }
        LanSubcommand::Revoke { peer_id, json } => {
            match dispatch_intent_traced(&Command::LanRevokePeer { peer_id }) {
                CommandResult::LanPeerRevoked { peer_id, revoked } => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&serde_json::json!({
                                "peerId": peer_id,
                                "revoked": revoked,
                            }))
                            .unwrap_or_default()
                        );
                    } else {
                        println!("Peer '{peer_id}' revoked={revoked}");
                    }
                    RecoveryResult::Success(())
                }
                CommandResult::Error { reason } => cli_err(reason),
                _ => cli_err("Unexpected LanRevokePeer response"),
            }
        }
        LanSubcommand::Send {
            peer,
            ws_url,
            kind,
            case,
            item,
            file,
            title,
            open_immediately,
            json,
        } => {
            let root = resolve_vault_root_dir();
            let handoff = match kind.trim().to_ascii_lowercase().as_str() {
                "chart_handoff" | "chart" => {
                    let cid = match case.as_deref() {
                        Some(v) => v,
                        None => return cli_err("--case is required for chart_handoff"),
                    };
                    let chid = match item.as_deref() {
                        Some(v) => v,
                        None => return cli_err("--item <chart_id> is required for chart_handoff"),
                    };
                    let c = match get_case(cid) {
                        Some(v) => v,
                        None => return cli_err(format!("Case '{cid}' not found")),
                    };
                    let rec = match c.charts.iter().find(|x| x.id == chid) {
                        Some(r) => r,
                        None => return cli_err(format!("Chart '{chid}' not found in case '{cid}'")),
                    };
                    LanDocumentHandoff {
                        kind: "chart_handoff".to_string(),
                        open_immediately,
                        target_case_id: Some(cid.to_string()),
                        title: title.or_else(|| Some(rec.label.clone())),
                        filename: None,
                        chart: Some({
                            let mut inp = crate::cases::record_to_chart_input(rec);
                            inp.id = Some(rec.id.clone());
                            crate::cases::attach_outgoing_chart_settings(&mut inp, "Received via LAN");
                            inp
                        }),
                        calculation: None,
                        bundle_inputs: None,
                        content_base64: None,
                        photo: None,
                        source_case_id: Some(cid.to_string()),
                        source_chart_id: Some(chid.to_string()),
                    }
                }
                "calculation_handoff" | "calculation" | "pcalc" => {
                    let cid = match case.as_deref() {
                        Some(v) => v,
                        None => return cli_err("--case is required for calculation_handoff"),
                    };
                    let calc_id = match item.as_deref() {
                        Some(v) => v,
                        None => return cli_err("--item <calc_id> is required for calculation_handoff"),
                    };
                    let c = match get_case(cid) {
                        Some(v) => v,
                        None => return cli_err(format!("Case '{cid}' not found")),
                    };
                    let calc = match c.calculations.iter().find(|x| x.id == calc_id) {
                        Some(v) => v.clone(),
                        None => return cli_err(format!("Calculation '{calc_id}' not found in case '{cid}'")),
                    };
                    LanDocumentHandoff {
                        kind: "calculation_handoff".to_string(),
                        open_immediately,
                        target_case_id: Some(cid.to_string()),
                        title: title.or_else(|| Some(calc.title.clone())),
                        filename: None,
                        chart: None,
                        calculation: Some(calc),
                        bundle_inputs: None,
                        content_base64: None,
                        photo: None,
                        source_case_id: None,
                        source_chart_id: None,
                    }
                }
                _ => {
                    let fpath = match file.as_deref() {
                        Some(v) => v,
                        None => return cli_err("--file <path> is required for exported_file handoff"),
                    };
                    let bytes = match std::fs::read(Path::new(fpath)) {
                        Ok(b) => b,
                        Err(e) => return cli_err(format!("Failed reading '{fpath}': {e}")),
                    };
                    let fname = Path::new(fpath)
                        .file_name()
                        .and_then(|s| s.to_str())
                        .unwrap_or("parabola_export.bin")
                        .to_string();
                    LanDocumentHandoff {
                        kind: "exported_file".to_string(),
                        open_immediately,
                        target_case_id: case,
                        title: title.or_else(|| Some(fname.clone())),
                        filename: Some(fname),
                        chart: None,
                        calculation: None,
                        bundle_inputs: None,
                        content_base64: Some(encode_base64_standard(&bytes)),
                        photo: None,
                        source_case_id: None,
                        source_chart_id: None,
                    }
                }
            };
            match ws_client_send_document_in_root(&root, &peer, ws_url.as_deref(), &handoff) {
                Ok(res) => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&res).unwrap_or_default()
                        );
                    } else {
                        println!(
                            "Delivered '{}' to peer '{}' -> {} (route={:?})",
                            res.kind, peer, res.message, res.open_route
                        );
                    }
                    RecoveryResult::Success(())
                }
                Err(e) => cli_err(e),
            }
        }
        LanSubcommand::Sync { peer, ws_url, json } => {
            let root = resolve_vault_root_dir();
            match ws_client_two_way_sync_in_root(&root, &peer, ws_url.as_deref()) {
                Ok((local_report, remote_report)) => {
                    if json {
                        println!(
                            "{}",
                            serde_json::to_string_pretty(&serde_json::json!({
                                "localMerge": local_report,
                                "remoteMerge": remote_report,
                            }))
                            .unwrap_or_default()
                        );
                    } else {
                        println!("Two-way LAN Vault Sync complete with peer '{peer}'!");
                        println!(
                            "  Local merge:  cases={}, charts={}, calcs={}",
                            local_report.restored_cases,
                            local_report.restored_charts,
                            local_report.restored_calculations
                        );
                        println!(
                            "  Remote merge: cases={}, charts={}, calcs={}",
                            remote_report.restored_cases,
                            remote_report.restored_charts,
                            remote_report.restored_calculations
                        );
                    }
                    RecoveryResult::Success(())
                }
                Err(e) => cli_err(e),
            }
        }
    }
}
