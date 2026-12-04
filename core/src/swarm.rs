//! What librqbit leaves out when a torrent stops: telling the tracker, and remembering who was
//! there. A tracker asked again too soon by a peer it still counts as active answers with a
//! placeholder instead of the swarm, so without these Start after Stop finds nobody.

use std::{
    collections::{HashMap, HashSet},
    net::SocketAddr,
    sync::Mutex,
    time::Duration,
};

use librqbit::{http_api_types::PeerStatsFilter, ManagedTorrent};
use url::Url;

/// Addresses kept for each torrent.
const REMEMBERED: usize = 200;
/// A tracker that does not answer must not hold up the Stop button for long.
const PATIENCE: Duration = Duration::from_secs(5);

#[derive(Default)]
pub struct Swarm {
    /// Peers seen in each torrent that stopped, by info hash. Kept only while the app runs.
    known: Mutex<HashMap<String, HashSet<SocketAddr>>>,
    client: reqwest::Client,
}

/// How a running torrent says goodbye, worked out while it still runs.
pub struct Goodbye(Vec<Url>);

impl Swarm {
    /// Peers to try straight away when this torrent starts again.
    pub fn known(&self, hash: &str) -> Vec<SocketAddr> {
        self.known.lock().map_or_else(|_| Vec::new(), |known| known.get(hash).into_iter().flatten().copied().collect())
    }

    /// Call before stopping a torrent. `port` is the one the session announces.
    pub fn leaving(&self, torrent: &ManagedTorrent, port: u16) -> Goodbye {
        // One that is paused already has said goodbye.
        let Some(live) = torrent.live() else { return Goodbye(Vec::new()) };
        let all: PeerStatsFilter = serde_json::from_value(serde_json::json!({ "state": "all" })).unwrap_or_default();
        let seen = live.per_peer_stats_snapshot(all);
        if let Ok(mut known) = self.known.lock() {
            let peers = known.entry(torrent.info_hash().as_string()).or_default();
            for address in seen.peers.keys().filter_map(|a| a.parse().ok()) {
                if peers.len() < REMEMBERED {
                    peers.insert(address);
                }
            }
        }

        let stats = torrent.stats();
        let escape = |bytes: &[u8]| bytes.iter().map(|b| format!("%{b:02X}")).collect::<String>();
        let announcement = format!(
            "info_hash={}&peer_id={}&event=stopped&port={port}&uploaded={}&downloaded={}&left={}&compact=1&numwant=0",
            escape(&torrent.shared.info_hash.0),
            escape(&torrent.shared.peer_id.0),
            stats.uploaded_bytes,
            stats.progress_bytes,
            stats.total_bytes.saturating_sub(stats.progress_bytes),
        );
        let addresses = torrent.shared.trackers.iter().filter(|t| matches!(t.scheme(), "http" | "https"));
        Goodbye(
            addresses
                .map(|tracker| {
                    let mut url = tracker.clone();
                    // The tracker's own parameters, such as a passkey, stay.
                    let query = match url.query() {
                        Some(own) => format!("{announcement}&{own}"),
                        None => announcement.clone(),
                    };
                    url.set_query(Some(&query));
                    url
                })
                .collect(),
        )
    }

    /// Call once the torrent has stopped, so that nothing announces it afterwards. Failures are
    /// ignored, and not reported: the address can hold a passkey.
    pub async fn say(&self, goodbye: Goodbye) {
        for url in goodbye.0 {
            let request = self.client.get(url).header("user-agent", librqbit::client_name_and_version()).timeout(PATIENCE);
            let _ = request.send().await;
        }
    }
}
