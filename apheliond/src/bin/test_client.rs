// Talks to apheliond over its Unix-domain socket, so it only exists on Unix.
#[cfg(not(unix))]
fn main() {
    eprintln!("test_client needs Unix-domain sockets");
}

#[cfg(unix)]
fn main() -> anyhow::Result<()> {
    client::main()
}

#[cfg(unix)]
mod client {
use tokio::net::UnixStream;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use parabola::intent::{Intent, IntentResult, Command, CommandResult};
use log::info;
use anyhow::Result;


fn is_rmp_unexpected_eof(err: &rmp_serde::decode::Error) -> bool {
    match err {
        rmp_serde::decode::Error::InvalidMarkerRead(e) => {
            e.kind() == std::io::ErrorKind::UnexpectedEof
        }
        rmp_serde::decode::Error::InvalidDataRead(e) => {
            e.kind() == std::io::ErrorKind::UnexpectedEof
        }
        _ => false,
    }
}

/// Sends one Command over a fresh connection and reads the complete
/// MessagePack response in a loop (handling payloads larger than 4KB).
async fn send_command(command: Command) -> Result<IntentResult> {
    let mut stream = UnixStream::connect(parabola::recon::apheliond_socket_path()).await?;
    let intent = Intent::Command(command);
    info!("Sending intent: {:?}", intent);

    let data = rmp_serde::to_vec(&intent)?;
    stream.write_all(&data).await?;

    let mut buf = Vec::with_capacity(8192);
    let mut chunk = [0u8; 4096];
    loop {
        let n = stream.read(&mut chunk).await?;
        if n == 0 {
            return Ok(rmp_serde::from_slice(&buf)?);
        }
        buf.extend_from_slice(&chunk[..n]);
        match rmp_serde::from_slice::<IntentResult>(&buf) {
            Ok(res) => return Ok(res),
            Err(e) if is_rmp_unexpected_eof(&e) => continue,
            Err(e) => return Err(e.into()),
        }
    }
}

#[tokio::main]
pub async fn main() -> Result<()> {
    env_logger::init();

    info!("Connecting to {}", parabola::recon::apheliond_socket_path().display());

    // 1. Live sky & diagnostics
    let result = send_command(Command::GetCurrentSky).await?;
    info!("Received current sky: {:?}", result);

    let result = send_command(Command::GetDiagnostics).await?;
    info!("Received diagnostics: {:?}", result);

    let result = send_command(Command::GetFlightRecord).await?;
    info!("Received flight record: {:?}", result);

    // 2. System catalog & city search
    let result = send_command(Command::GetSystemCatalog).await?;
    if let IntentResult::CommandResult(CommandResult::SystemCatalog { catalog }) = &result {
        info!(
            "Received system catalog: {} house systems, {} ayanamsas, {} lots, {} bodies",
            catalog.house_systems.len(),
            catalog.ayanamsas.len(),
            catalog.lots.len(),
            catalog.bodies.len()
        );
    } else {
        info!("Received system catalog: {:?}", result);
    }

    let result = send_command(Command::SearchCities {
        query: "Fairfax, VA".to_string(),
        limit: 5,
    }).await?;
    info!("Received SearchCities: {:?}", result);

    // 3. Full chart analysis (Tropical & Sidereal Lahiri)
    let jd_ut = 2450945.7083333335; // 1998-05-12 05:00 UT
    let result = send_command(Command::GetChartAnalysis {
        jd_ut,
        lat: 38.84622,
        lon: -77.30637,
        hsys: "W".to_string(),
        sidereal_ayanamsa: None,
        body_ids: vec![],
        sidereal_config: None,
        options: None,
    }).await?;
    if let IntentResult::CommandResult(CommandResult::ChartAnalysis { analysis }) = &result {
        info!(
            "Received GetChartAnalysis: {} planets, {} lots, {} aspects, {} midpoints, ephe={}, day={}",
            analysis.planets.len(),
            analysis.lots.len(),
            analysis.aspects.len(),
            analysis.midpoints.len(),
            analysis.ephemeris_source,
            analysis.is_day_chart
        );
    } else {
        info!("Received GetChartAnalysis: {:?}", result);
    }

    // 4. Core query intents & >4KB payload test (e.g. 2000 body IDs in request)
    let large_body_list: Vec<i32> = (0..2000).map(|i| i % 10).collect();
    let result = send_command(Command::GetChartPlanets {
        jd_ut,
        body_ids: large_body_list,
    }).await?;
    if let IntentResult::CommandResult(CommandResult::ChartPlanets { planets }) = &result {
        info!("Received >4KB GetChartPlanets batch: count={}", planets.len());
    }

    let result = send_command(Command::GetBodyRegistry).await?;
    if let IntentResult::CommandResult(CommandResult::BodyRegistry { bodies, default_body_ids }) = &result {
        info!("Received body registry: {} known bodies, {} in default set", bodies.len(), default_body_ids.len());
    }

    let result = send_command(Command::GetChartHouses {
        jd_ut,
        lat: 38.84622,
        lon: -77.30637,
        hsys: "P".to_string(),
    }).await?;
    info!("Received chart houses: {:?}", result);

    let result = send_command(Command::GetCityCoordinates { name: "London".to_string() }).await?;
    info!("Received city coordinates: {:?}", result);

    let result = send_command(Command::GetCityCoordinates { name: "".to_string() }).await?;
    info!("Received city coordinates (empty name, should be validation error): {:?}", result);

    let result = send_command(Command::FindPlanetIngress {
        jd_start: jd_ut,
        jd_end: jd_ut + 400.0,
        planet_id: 0,
        target_lon: 0.0,
        forward: true,
    }).await?;
    info!("Received planet ingress: {:?}", result);

    // 5. 7-Lot ZR + L8 drill-down
    let result = send_command(Command::GetZrPeriods {
        jd_ut,
        lat: 38.84622,
        lon: -77.30637,
        hsys: "P".to_string(),
        span_years: 100.0,
        use_spirit: false,
        lot_index: Some(2), // Eros
        body_ids: vec![],
        sidereal_ayanamsa: None,
        sidereal_config: None,
    }).await?;
    if let IntentResult::CommandResult(CommandResult::ZrPeriods { l1, l2 }) = &result {
        info!("Received ZR (Lot of Eros): l1_count={} l2_count={}", l1.len(), l2.len());
    }

    let result = send_command(Command::GetZrSubperiods {
        parent_start_jd: jd_ut,
        parent_end_jd: jd_ut + 0.01,
        parent_sign: "Aries".to_string(),
        level: 8,
    }).await?;
    if let IntentResult::CommandResult(CommandResult::ZrSubperiods { periods }) = &result {
        info!("Received ZR L8 subperiods: count={}", periods.len());
    }

    // 6. ACG Map Data & Lunation Forensics
    let result = send_command(Command::GetAcgMapData {
        jd_ut,
        max_orb_deg: 5.0,
        body_ids: vec![],
    }).await?;
    if let IntentResult::CommandResult(CommandResult::AcgMapData { map }) = &result {
        info!(
            "Received GetAcgMapData: {} body curves, {} city markers, {} parans",
            map.curves.len(),
            map.cities.len(),
            map.parans.len()
        );
    }

    let result = send_command(Command::GetAcgParans {
        jd_ut,
        body_ids: vec![],
    }).await?;
    if let IntentResult::CommandResult(CommandResult::AcgParans { parans }) = &result {
        info!("Received GetAcgParans: count={}", parans.len());
    }

    let result = send_command(Command::ExplainAcgFeature {
        topic: "line".to_string(),
        planet_a: Some("Venus".to_string()),
        angle_a: Some("MC".to_string()),
        planet_b: None,
        angle_b: None,
        lat_deg: None,
    }).await?;
    if let IntentResult::CommandResult(CommandResult::AcgExplanation { explanation }) = &result {
        info!("Received ExplainAcgFeature: {} ({})", explanation.title, explanation.kb_slug);
    }

    let result = send_command(Command::GetLunationContext {
        jd_event: jd_ut,
        days_before: 60.0,
        days_after: 60.0,
        sidereal_ayanamsa: None,
        sidereal_config: None,
    }).await?;
    if let IntentResult::CommandResult(CommandResult::LunationContext { context }) = &result {
        info!(
            "Received GetLunationContext: phase={} voc={} links={} events={}",
            context.moon_phase_name,
            context.is_moon_void_of_course,
            context.links.len(),
            context.events.len()
        );
    }

    // 7. SubscribeEvents stream check
    info!("Connecting again for SubscribeEvents...");
    let mut stream2 = UnixStream::connect(parabola::recon::apheliond_socket_path()).await?;
    let sub_intent = Intent::Command(Command::SubscribeEvents);
    let sub_data = rmp_serde::to_vec(&sub_intent)?;
    stream2.write_all(&sub_data).await?;

    let mut buf = vec![0u8; 65536];
    let n2 = stream2.read(&mut buf).await?;
    let result2: IntentResult = rmp_serde::from_slice(&buf[..n2])?;
    info!("Subscription response: {:?}", result2);

    info!("Waiting for an event (timeout 2s)...");
    match tokio::time::timeout(std::time::Duration::from_secs(2), stream2.read(&mut buf)).await {
        Ok(Ok(n)) => {
            let event: Intent = rmp_serde::from_slice(&buf[..n])?;
            info!("Received event: {:?}", event);
        },
        Ok(Err(e)) => info!("Error reading event: {}", e),
        Err(_) => info!("Timeout waiting for event (expected since scheduler sleeps for 60s)"),
    }

    Ok(())
}
}
