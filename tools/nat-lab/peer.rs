// Two-process, single-transport probe. No real screen or input capture.
use openuu_core::{
    identity::DeviceIdentity,
    protocol::pb,
    transport::*,
    tsnet,
    wan::{bind_iroh_endpoint_with_port, OpenUUTicket, PinRateLimiter},
};
use serde_json::json;
use std::{
    io::{self, Write},
    path::Path,
    time::{Duration, Instant},
};
use tokio::time::{sleep, timeout};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
const PIN: &str = "lab-only";

mod smart;

fn main() -> Result<()> {
    init_crypto();
    let mut id = DeviceIdentity::load_or_create(Some(Path::new("/state/device")), None)?;
    let args: Vec<_> = std::env::args().collect();
    if args[1] == "id" {
        println!("{}", id.endpoint_id_str());
        return Ok(());
    }
    let host = args[1] == "host";
    let ts = args.get(2).is_some_and(|s| s == "ts");
    let started = Instant::now();
    id.wan_config.relay_url = "http://192.0.0.11:3340/".into();
    id.wan_config.relay_auth_token.clear();
    if args[1].starts_with("smart-") {
        return smart::check(id, &args);
    }
    probe(id, args, host, ts, started)
}

#[tokio::main(worker_threads = 3)]
async fn probe(
    id: DeviceIdentity,
    args: Vec<String>,
    host: bool,
    ts: bool,
    started: Instant,
) -> Result<()> {
    let mut iroh = None;
    let mut overlay = None;
    let mut ticket = String::new();
    if ts {
        let dir = tsnet::state_dir().unwrap();
        let ep = if host {
            bind_tsnet_host(&id, &dir, 39481).await?
        } else {
            tsnet::bind(Some(&id), &dir, 0, None).await?
        };
        eprintln!("tsnet online {}", ep.local_addr()?);
        overlay = Some(ep);
    } else {
        let (ep, stun) =
            bind_iroh_endpoint_with_port(&id, false, host, if host { args[3].parse()? } else { 0 })
                .await?;
        timeout(Duration::from_secs(5), ep.online()).await?;
        ticket = OpenUUTicket::from_endpoint(&ep, &id, 39481).encode()?;
        eprintln!(
            "iroh online {:?} {:?}",
            stun.external_addrs,
            ep.addr().relay_urls().collect::<Vec<_>>()
        );
        iroh = Some(ep);
    }
    let setup = started.elapsed().as_millis();
    if host {
        println!(
            "{}",
            json!({"id":id.endpoint_id_str(),"fp":id.cert_fingerprint,"ticket":ticket,"setup_ms":setup})
        );
        io::stdout().flush()?;
        let (session, mut ch) = if let Some(ep) = &overlay {
            let (s, c, _) = accept_client_session(ep, &id, Some(PIN)).await?;
            (s, c)
        } else {
            let (s, c, _, _) = accept_iroh_session(
                iroh.as_ref().unwrap(),
                &id,
                Some(PIN),
                &PinRateLimiter::default(),
            )
            .await?;
            (s, c)
        };
        while let Some(msg) = ch.control_rx.recv().await {
            if matches!(
                msg.payload,
                Some(pb::control_envelope::Payload::TextCommit(_))
            ) {
                session.send_control(&msg).await?;
            }
        }
        return Ok(());
    }
    let remote = &args[3];
    let start = Instant::now();
    let (session, mut ch) = if ts {
        let transport = dial_tsnet_peer(&id, remote, 39481, args[4].clone()).await?;
        let (s, c, _, _, _) = transport.handshake(&id, PIN).await?;
        (s, c)
    } else {
        let target = OpenUUTicket::decode(&args[5])?.to_endpoint_addr(&[])?;
        let (s, c, _, _) = connect_via_iroh(iroh.as_ref().unwrap(), &id, target, PIN).await?;
        (s, c)
    };
    let mut first = None;
    let mut direct = None;
    let mut last;
    let mut seq = 0;
    let mut streak = 0;
    let mut best = 0;
    loop {
        seq += 1;
        let packet = pb::ControlEnvelope {
            seq,
            payload: Some(pb::control_envelope::Payload::TextCommit(
                pb::TextCommitEvent {
                    window_id: 1,
                    text: "L".repeat(1024),
                },
            )),
        };
        session.send_control(&packet).await?;
        timeout(Duration::from_secs(2), async {
            while let Some(msg) = ch.control_rx.recv().await {
                if msg == packet {
                    return true;
                }
            }
            false
        })
        .await?
        .then_some(())
        .ok_or("peer closed")?;
        let elapsed = start.elapsed().as_millis();
        first.get_or_insert(elapsed);
        last = if ts {
            match tsnet::lookup(&id, remote).await?.1 {
                2 => "direct",
                1 => "relay",
                _ => "unknown",
            }
        } else {
            let paths = session.iroh_connection().unwrap().paths();
            match paths.iter().find(|p| p.is_selected()) {
                Some(p) if p.is_relay() => "relay",
                Some(_) => "direct",
                None => "unknown",
            }
        };
        if last == "direct" {
            direct.get_or_insert(elapsed);
            streak += 1;
            best = best.max(streak);
        } else {
            streak = 0
        }
        if elapsed >= 6000 {
            break;
        }
        sleep(Duration::from_millis(120)).await;
    }
    println!(
        "{}",
        json!({"setup_ms":setup,"first_echo_ms":first,"first_direct_ms":direct,"final":last,"direct_streak":best,"echoes":seq})
    );
    session.close();
    Ok(())
}
