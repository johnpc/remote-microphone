//! Bonjour browse for phones advertising `_remotemic._tcp`.

use anyhow::{anyhow, Result};
use mdns_sd::{ServiceDaemon, ServiceEvent};
use std::net::{IpAddr, SocketAddr};
use std::time::{Duration, Instant};

pub const SERVICE_TYPE: &str = "_remotemic._tcp.local.";

/// Returns the first phone found within `timeout`.
pub fn find_phone(timeout: Duration) -> Result<(String, SocketAddr)> {
    let daemon = ServiceDaemon::new()?;
    let receiver = daemon.browse(SERVICE_TYPE)?;
    let deadline = Instant::now() + timeout;
    while Instant::now() < deadline {
        if let Ok(ServiceEvent::ServiceResolved(info)) =
            receiver.recv_timeout(Duration::from_millis(250))
        {
            if let Some(ip) = info
                .get_addresses()
                .iter()
                .find(|a| matches!(a, IpAddr::V4(_)))
            {
                let _ = daemon.shutdown();
                return Ok((
                    info.get_fullname().to_string(),
                    SocketAddr::new(*ip, info.get_port()),
                ));
            }
        }
    }
    let _ = daemon.shutdown();
    Err(anyhow!(
        "no Remote Mic phone found in {timeout:?}; is the app running and on this Wi-Fi?"
    ))
}
