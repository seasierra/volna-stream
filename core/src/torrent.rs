//! librqbit session plus a loopback HTTP server that lets the player read a file while it downloads.

use std::{
    collections::HashSet,
    io::SeekFrom,
    path::{Path as Folder, PathBuf},
    sync::Arc,
    time::Duration,
};

use anyhow::{Context, Result};
use axum::{
    body::Body,
    extract::{Path, State},
    http::{header, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Router,
};
use librqbit::{
    dht::DhtPersistenceConfig, AddTorrent, AddTorrentOptions, DhtSessionConfig, Magnet, ManagedTorrent, Session, SessionOptions,
    SessionPersistenceConfig,
};
use serde::Serialize;
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio_util::io::ReaderStream;

use crate::swarm::{Goodbye, Swarm};

/// How long to wait for someone to send what a magnet link only names.
const PATIENCE: Duration = Duration::from_secs(90);

const VIDEO: &[&str] = &["mp4", "mkv", "avi", "wmv", "mov", "m4v", "mpg", "mpeg", "ts", "m2ts", "webm", "flv", "vob"];

#[derive(Serialize)]
pub struct File {
    pub index: usize,
    pub name: String,
    pub size: u64,
}

#[derive(Serialize)]
pub struct Release {
    pub torrent: usize,
    /// Identifies the torrent from one run to the next.
    pub hash: String,
    pub files: Vec<File>,
}

#[derive(Serialize)]
pub struct Progress {
    pub done: u64,
    pub total: u64,
    /// `initializing`, `live`, `paused` or `error`.
    pub state: String,
    pub error: Option<String>,
    pub down_speed: u64,
    /// Peers connected now, and all the tracker has told us about.
    pub peers: usize,
    pub found: usize,
}

#[derive(Serialize)]
pub struct Download {
    pub torrent: usize,
    pub name: String,
    /// `initializing`, `live`, `paused` or `error`.
    pub state: String,
    pub error: Option<String>,
    /// Bytes of the selected files; `total` is zero when nothing is selected.
    pub done: u64,
    pub total: u64,
    pub uploaded: u64,
    pub down_speed: u64,
    pub up_speed: u64,
}

#[derive(Serialize)]
pub struct Downloads {
    pub folder: String,
    pub items: Vec<Download>,
}

pub struct Engine {
    session: Arc<Session>,
    folder: PathBuf,
    base: String,
    swarm: Swarm,
}

#[derive(Clone)]
struct Server {
    session: Arc<Session>,
    token: Arc<str>,
}

impl Engine {
    /// Starts the session, restoring the torrents remembered in `state`.
    pub async fn start(folder: PathBuf, state: PathBuf) -> Result<Self> {
        let session = Session::new_with_opts(
            folder.clone(),
            SessionOptions {
                // A magnet link may name no tracker, so peers are also looked for in the open network.
                dht: discovery(&state),
                disable_local_service_discovery: cfg!(test),
                persistence: Some(SessionPersistenceConfig::Json { folder: Some(state) }),
                fastresume: true,
                ..Default::default()
            },
        )
        .await?;

        let token = crate::token()?;

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
        let base = format!("http://{}/{token}", listener.local_addr()?);
        let router = Router::new()
            .route("/{token}/{torrent}/{file}", get(serve))
            .with_state(Server { session: session.clone(), token: token.into() });
        tokio::spawn(async move {
            if let Err(error) = axum::serve(listener, router).await {
                eprintln!("stream server stopped: {error}");
            }
        });
        Ok(Self { session, folder, base, swarm: Swarm::default() })
    }

    fn handle(&self, torrent: usize) -> Result<Arc<ManagedTorrent>> {
        self.session.get(torrent.into()).context("unknown torrent")
    }

    /// Adds the torrent a magnet link names, with no file selected: nothing downloads until the
    /// user picks one.
    pub async fn add_magnet(&self, link: &str) -> Result<Release> {
        let link = link.trim();
        // librqbit would also fetch web addresses, which are not what was asked for.
        anyhow::ensure!(link.starts_with("magnet:?"), "That is not a magnet link.");
        let magnet = Magnet::parse(link).context("That magnet link could not be read.")?;
        let hash = magnet.as_id20().context("That magnet link has no BitTorrent v1 hash.")?.as_string();
        tokio::time::timeout(PATIENCE, self.insert(AddTorrent::from_url(link), &hash))
            .await
            .context("Nobody has sent the torrent's contents yet. Try again later.")?
    }

    /// The same from a torrent file, for making test torrents.
    #[cfg(test)]
    async fn add(&self, bytes: Vec<u8>) -> Result<Release> {
        let hash = librqbit::torrent_from_bytes(&bytes).context("not a torrent file")?.info_hash.as_string();
        self.insert(AddTorrent::from_bytes(bytes), &hash).await
    }

    async fn insert(&self, source: AddTorrent<'_>, hash: &str) -> Result<Release> {
        let options = AddTorrentOptions {
            only_files: Some(Vec::new()),
            overwrite: true,
            initial_peers: Some(self.swarm.known(hash)),
            ..Default::default()
        };
        let response = self.session.add_torrent(source, Some(options)).await?;
        let (torrent, handle) = match response {
            librqbit::AddTorrentResponse::Added(id, h) | librqbit::AddTorrentResponse::AlreadyManaged(id, h) => (id, h),
            librqbit::AddTorrentResponse::ListOnly(_) => anyhow::bail!("torrent was not added"),
        };
        handle.wait_until_initialized().await?;
        release(torrent, &handle)
    }

    pub async fn files(&self, torrent: usize) -> Result<Release> {
        let handle = self.handle(torrent)?;
        handle.wait_until_initialized().await?;
        release(torrent, &handle)
    }

    /// The torrent with this info hash, if the session still has it.
    pub fn lookup(&self, hash: &str) -> Option<usize> {
        self.session.with_torrents(|torrents| {
            for (id, handle) in torrents {
                if handle.info_hash().as_string() == hash {
                    return Some(id);
                }
            }
            None
        })
    }

    pub fn downloads(&self) -> Downloads {
        let handles: Vec<_> = self
            .session
            .with_torrents(|torrents| torrents.map(|(id, handle)| (id, handle.clone())).collect());
        let mut items: Vec<_> = handles.into_iter().map(|(id, handle)| describe(id, &handle)).collect();
        items.sort_by_key(|d| d.torrent);
        Downloads { folder: self.folder.display().to_string(), items }
    }

    pub async fn set_paused(&self, torrent: usize, paused: bool) -> Result<()> {
        let handle = self.handle(torrent)?;
        match (handle.is_paused(), paused) {
            (false, true) => {
                let goodbye = self.leaving(&handle);
                self.session.pause(&handle).await?;
                self.swarm.say(goodbye).await;
                Ok(())
            }
            (true, false) => self.session.unpause(&handle).await,
            _ => Ok(()),
        }
    }

    /// Forgets a torrent, optionally deleting what it downloaded.
    pub async fn remove(&self, torrent: usize, delete_files: bool) -> Result<()> {
        let goodbye = self.leaving(&*self.handle(torrent)?);
        self.session.delete(torrent.into(), delete_files).await?;
        self.swarm.say(goodbye).await;
        Ok(())
    }

    fn leaving(&self, handle: &ManagedTorrent) -> Goodbye {
        // The port librqbit announces when, as here, it accepts no connections.
        self.swarm.leaving(handle, self.session.announce_port().unwrap_or(4240))
    }

    /// Adds files to what is downloading, resuming the torrent if it was paused.
    pub async fn download(&self, torrent: usize, files: &[usize]) -> Result<()> {
        let handle = self.handle(torrent)?;
        // Just after a start, remembered torrents are still checking their files.
        handle.wait_until_initialized().await?;
        let mut wanted: HashSet<usize> = handle.only_files().unwrap_or_default().into_iter().collect();
        wanted.extend(files);
        self.session.update_only_files(&handle, &wanted).await?;
        self.set_paused(torrent, false).await
    }

    /// Selects the file for download and returns the address to play it from.
    pub async fn stream_url(&self, torrent: usize, file: usize) -> Result<String> {
        self.download(torrent, &[file]).await?;
        Ok(format!("{}/{torrent}/{file}", self.base))
    }

    pub fn progress(&self, torrent: usize) -> Result<Progress> {
        let handle = self.handle(torrent)?;
        let d = describe(torrent, &handle);
        let (peers, found) = handle
            .stats()
            .live
            .map_or((0, 0), |l| (l.snapshot.peer_stats.live as usize, l.snapshot.peer_stats.seen as usize));
        Ok(Progress { done: d.done, total: d.total, state: d.state, error: d.error, down_speed: d.down_speed, peers, found })
    }
}

/// The distributed peer table, remembered beside the session. Tests keep to this machine.
fn discovery(state: &Folder) -> Option<DhtSessionConfig> {
    let remembered = DhtPersistenceConfig { config_filename: Some(state.join("dht.json")), ..Default::default() };
    (!cfg!(test)).then(|| DhtSessionConfig { persistence: Some(remembered), ..Default::default() })
}

fn release(torrent: usize, handle: &ManagedTorrent) -> Result<Release> {
    Ok(Release { torrent, hash: handle.info_hash().as_string(), files: video_files(handle)? })
}

fn video_files(handle: &ManagedTorrent) -> Result<Vec<File>> {
    handle.with_metadata(|metadata| {
        metadata
            .file_infos
            .iter()
            .enumerate()
            .filter(|(_, f)| {
                f.relative_filename
                    .extension()
                    .and_then(|e| e.to_str())
                    .is_some_and(|e| VIDEO.contains(&e.to_ascii_lowercase().as_str()))
            })
            .map(|(index, f)| File { index, name: f.relative_filename.display().to_string(), size: f.len })
            .collect()
    })
}

fn describe(torrent: usize, handle: &ManagedTorrent) -> Download {
    let stats = handle.stats();
    let selected = handle.only_files();
    let (done, total) = handle
        .with_metadata(|metadata| {
            metadata
                .file_infos
                .iter()
                .enumerate()
                .filter(|(i, _)| selected.as_ref().is_none_or(|s| s.contains(i)))
                .fold((0, 0), |(done, total), (i, f)| {
                    (done + stats.file_progress.get(i).copied().unwrap_or(0), total + f.len)
                })
        })
        .unwrap_or_default();
    // librqbit's "mbps" is mebibytes per second.
    let bytes = |mib: f64| (mib * 1024.0 * 1024.0) as u64;
    Download {
        torrent,
        name: handle.name().unwrap_or_else(|| format!("Torrent {torrent}")),
        state: stats.state.to_string(),
        error: stats.error.clone(),
        done,
        total,
        uploaded: stats.uploaded_bytes,
        down_speed: stats.live.as_ref().map_or(0, |l| bytes(l.download_speed.mbps)),
        up_speed: stats.live.as_ref().map_or(0, |l| bytes(l.upload_speed.mbps)),
    }
}

/// First and last byte requested by a `Range` header, clamped to the file.
fn range(headers: &HeaderMap, len: u64) -> Option<(u64, u64)> {
    let value = headers.get(header::RANGE)?.to_str().ok()?.strip_prefix("bytes=")?;
    let (start, end) = value.split_once('-')?;
    let last = len.checked_sub(1)?;
    if start.is_empty() {
        let suffix: u64 = end.parse().ok()?;
        return Some((len.saturating_sub(suffix), last));
    }
    let start: u64 = start.parse().ok()?;
    let end = if end.is_empty() { last } else { end.parse::<u64>().ok()?.min(last) };
    (start <= end).then_some((start, end))
}

async fn serve(
    State(server): State<Server>,
    Path((token, torrent, file)): Path<(String, usize, usize)>,
    headers: HeaderMap,
) -> Response {
    if token.as_str() != &*server.token {
        return StatusCode::NOT_FOUND.into_response();
    }
    match open(&server, torrent, file, &headers).await {
        Ok(response) => response,
        Err(error) => (StatusCode::INTERNAL_SERVER_ERROR, format!("{error:#}")).into_response(),
    }
}

async fn open(server: &Server, torrent: usize, file: usize, headers: &HeaderMap) -> Result<Response> {
    let handle = server.session.get(torrent.into()).context("unknown torrent")?;
    let len = handle.with_metadata(|m| m.file_infos.get(file).map(|f| f.len))?.context("unknown file")?;
    let mut stream = handle.stream(file).await?;
    let requested = range(headers, len);
    let (start, end) = requested.unwrap_or((0, len.saturating_sub(1)));
    if start >= len {
        return Ok((StatusCode::RANGE_NOT_SATISFIABLE, [(header::CONTENT_RANGE, format!("bytes */{len}"))]).into_response());
    }
    stream.seek(SeekFrom::Start(start)).await?;
    let count = end - start + 1;
    let mut response = Response::builder()
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CONTENT_LENGTH, count);
    if requested.is_some() {
        response = response
            .status(StatusCode::PARTIAL_CONTENT)
            .header(header::CONTENT_RANGE, format!("bytes {start}-{end}/{len}"));
    }
    Ok(response.body(Body::from_stream(ReaderStream::with_capacity(stream.take(count), 64 * 1024)))?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_ranges() {
        let with = |v: &str| {
            let mut h = HeaderMap::new();
            h.insert(header::RANGE, v.parse().unwrap());
            range(&h, 100)
        };
        assert_eq!(with("bytes=0-"), Some((0, 99)));
        assert_eq!(with("bytes=10-19"), Some((10, 19)));
        assert_eq!(with("bytes=-10"), Some((90, 99)));
        assert_eq!(with("bytes=50-500"), Some((50, 99)));
        assert_eq!(with("bytes=20-10"), None);
    }

    /// What the player sees: the stream address serves the file, in parts when asked.
    #[tokio::test(flavor = "multi_thread")]
    async fn streams_a_downloaded_file() {
        let root = std::env::temp_dir().join(format!("volnastream-test-play-{}", std::process::id()));
        let folder = root.join("downloads");
        std::fs::create_dir_all(&folder).unwrap();
        let sound = folder.join("sample.wav");
        let data = 10 * 16_000u32;
        let mut wav = Vec::new();
        wav.extend(b"RIFF");
        wav.extend((36 + data).to_le_bytes());
        wav.extend(b"WAVEfmt ");
        for (value, width) in [(16u32, 4), (1, 2), (1, 2), (8000, 4), (16_000, 4), (2, 2), (16, 2)] {
            wav.extend(&value.to_le_bytes()[..width]);
        }
        wav.extend(b"data");
        wav.extend(data.to_le_bytes());
        wav.resize(wav.len() + data as usize, 0);
        std::fs::write(&sound, &wav).unwrap();
        let spawner = librqbit::spawn_utils::BlockingSpawner::new(1);
        let torrent = librqbit::create_torrent(&sound, Default::default(), &spawner).await.unwrap();
        let bytes = torrent.as_bytes().unwrap().to_vec();

        let engine = Engine::start(folder, root.join("session")).await.unwrap();
        let release = engine.add(bytes).await.unwrap();
        let url = engine.stream_url(release.torrent, 0).await.unwrap();
        let client = reqwest::Client::new();
        let whole = client.get(&url).send().await.unwrap().bytes().await.unwrap();
        let part = client.get(&url).header("range", "bytes=0-3").send().await.unwrap();
        let (status, part) = (part.status().as_u16(), part.bytes().await.unwrap());
        engine.session.stop().await;
        let _ = std::fs::remove_dir_all(root);
        assert_eq!(whole.as_ref(), wav.as_slice());
        assert_eq!((status, part.as_ref()), (206, b"RIFF".as_slice()));
    }

    /// Stop, then Start again: the same torrent has to work after its files were deleted.
    #[tokio::test(flavor = "multi_thread")]
    async fn runs_again_after_removal() {
        for (case, complete, listening, restart) in [
            ("complete", true, false, false),
            ("partial", false, false, false),
            ("partial-playing", false, true, false),
            ("partial-playing-restart", false, true, true),
        ] {
            let root = std::env::temp_dir().join(format!("volnastream-test-again-{case}-{}", std::process::id()));
            let (folder, state) = (root.join("downloads"), root.join("session"));
            std::fs::create_dir_all(&folder).unwrap();
            let video = folder.join("sample.mp4");
            std::fs::write(&video, vec![7u8; 3_000_000]).unwrap();
            let spawner = librqbit::spawn_utils::BlockingSpawner::new(1);
            let torrent = librqbit::create_torrent(&video, Default::default(), &spawner).await.unwrap();
            let bytes = torrent.as_bytes().unwrap().to_vec();
            if !complete {
                std::fs::remove_file(&video).unwrap();
            }
            let soon = std::time::Duration::from_secs(10);
            let mut engine = Engine::start(folder.clone(), state.clone()).await.unwrap();
            let client = reqwest::Client::new();
            for round in 0..3 {
                let at = format!("{case}, round {round}");
                let release = tokio::time::timeout(soon, engine.add(bytes.clone())).await.expect(&at).expect(&at);
                let url = tokio::time::timeout(soon, engine.stream_url(release.torrent, 0)).await.expect(&at).expect(&at);
                let player = listening.then(|| tokio::spawn(client.get(&url).send()));
                tokio::time::sleep(std::time::Duration::from_millis(500)).await;
                let progress = engine.progress(release.torrent).expect(&at);
                assert_eq!((progress.state.as_str(), progress.error), ("live", None), "{at}");
                let saved = std::fs::read_to_string(state.join("session.json")).expect(&at);
                assert!(saved.contains(&release.hash), "{at}: not remembered: {saved}");
                tokio::time::timeout(soon, engine.remove(release.torrent, true)).await.expect(&at).expect(&at);
                tokio::time::sleep(std::time::Duration::from_millis(200)).await;
                let left: Vec<_> = std::fs::read_dir(&state).unwrap().map(|e| e.unwrap().file_name()).collect();
                assert_eq!(left, ["session.json"], "{at}: left in the session folder");
                assert!(!video.exists(), "{at}: file left behind");
                if let Some(player) = player {
                    player.abort();
                }
                if restart {
                    engine.session.stop().await;
                    drop(engine);
                    engine = Engine::start(folder.clone(), state.clone()).await.unwrap();
                }
            }
            engine.session.stop().await;
            let _ = std::fs::remove_dir_all(root);
        }
    }

    /// The same for a release of several files in folders, stopped while running or paused.
    #[tokio::test(flavor = "multi_thread")]
    async fn runs_again_after_removing_a_folder() {
        for (case, complete, paused, delete) in
            [("delete", true, false, true), ("paused", false, true, true), ("keep", true, true, false), ("partial", false, false, true)]
        {
            let root = std::env::temp_dir().join(format!("volnastream-test-folder-{case}-{}", std::process::id()));
            let (folder, state) = (root.join("downloads"), root.join("session"));
            let pack = folder.join("pack");
            std::fs::create_dir_all(pack.join("inner")).unwrap();
            std::fs::write(pack.join("one.mp4"), vec![1u8; 2_000_000]).unwrap();
            std::fs::write(pack.join("inner").join("two.mp4"), vec![2u8; 1_000_000]).unwrap();
            let spawner = librqbit::spawn_utils::BlockingSpawner::new(1);
            let torrent = librqbit::create_torrent(&pack, Default::default(), &spawner).await.unwrap();
            let bytes = torrent.as_bytes().unwrap().to_vec();
            if !complete {
                std::fs::remove_dir_all(&pack).unwrap();
            }
            let soon = std::time::Duration::from_secs(10);
            let engine = Engine::start(folder, state).await.unwrap();
            for round in 0..3 {
                let at = format!("{case}, round {round}");
                let release = tokio::time::timeout(soon, engine.add(bytes.clone())).await.expect(&at).expect(&at);
                assert_eq!(release.files.len(), 2, "{at}");
                tokio::time::timeout(soon, engine.download(release.torrent, &[0, 1])).await.expect(&at).expect(&at);
                tokio::time::sleep(std::time::Duration::from_millis(500)).await;
                let progress = engine.progress(release.torrent).expect(&at);
                assert_eq!((progress.state.as_str(), progress.error, progress.total), ("live", None, 3_000_000), "{at}");
                if paused {
                    engine.set_paused(release.torrent, true).await.expect(&at);
                }
                tokio::time::timeout(soon, engine.remove(release.torrent, delete)).await.expect(&at).expect(&at);
            }
            engine.session.stop().await;
            let _ = std::fs::remove_dir_all(root);
        }
    }

    /// With a seeder and a tracker on this machine. Like the real one, the tracker names the seeder
    /// once, then answers a quick return with a placeholder peer and a long wait. Start after Stop
    /// still has to reach the seeder, and Stop has to tell the tracker.
    #[tokio::test(flavor = "multi_thread")]
    async fn reconnects_to_peers_after_removal() {
        let root = std::env::temp_dir().join(format!("volnastream-test-peers-{}", std::process::id()));
        let (seed, folder) = (root.join("seed"), root.join("downloads"));
        std::fs::create_dir_all(&seed).unwrap();
        let video = seed.join("sample.mp4");
        std::fs::write(&video, vec![9u8; 3_000_000]).unwrap();

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let tracker = format!("http://{}/announce", listener.local_addr().unwrap());
        let spawner = librqbit::spawn_utils::BlockingSpawner::new(1);
        let options = librqbit::CreateTorrentOptions { trackers: vec![tracker.clone()], ..Default::default() };
        let torrent = librqbit::create_torrent(&video, options, &spawner).await.unwrap();
        let bytes = torrent.as_bytes().unwrap().to_vec();
        let hash = librqbit::torrent_from_bytes(&bytes).unwrap().info_hash.as_string();
        let link = format!("magnet:?xt=urn:btih:{hash}&tr={}", url::form_urlencoded::byte_serialize(tracker.as_bytes()).collect::<String>());

        let seeder = Session::new_with_opts(
            seed.clone(),
            SessionOptions {
                dht: None,
                disable_local_service_discovery: true,
                disable_trackers: true,
                listen: Some(librqbit::ListenerOptions { listen_addr: "127.0.0.1:0".parse().unwrap(), ..Default::default() }),
                ..Default::default()
            },
        )
        .await
        .unwrap();
        let add = AddTorrentOptions { overwrite: true, ..Default::default() };
        seeder.add_torrent(AddTorrent::from_bytes(bytes.clone()), Some(add)).await.unwrap();
        let port = seeder.announce_port().or(seeder.listen_addr().map(|a| a.port())).unwrap();
        let answer = |peer: [u8; 4], port: u16| {
            let mut answer = b"d8:intervali1800e5:peers6:".to_vec();
            answer.extend(peer);
            answer.extend(port.to_be_bytes());
            answer.push(b'e');
            answer
        };
        let (first, later) = (answer([127, 0, 0, 1], port), answer([10, 254, 254, 247], 64765));
        let asked = Arc::new(std::sync::Mutex::new(Vec::<String>::new()));
        let log = asked.clone();
        let router = Router::new().route(
            "/announce",
            get(move |axum::extract::RawQuery(query): axum::extract::RawQuery| {
                let mut log = log.lock().unwrap();
                log.push(query.unwrap_or_default());
                std::future::ready(if log.len() == 1 { first.clone() } else { later.clone() })
            }),
        );
        tokio::spawn(async move { axum::serve(listener, router).await });

        let engine = Engine::start(folder, root.join("session")).await.unwrap();
        assert!(engine.add_magnet("http://localhost/file.torrent").await.is_err());
        for round in 0..3 {
            let release = engine.add_magnet(&link).await.unwrap();
            assert_eq!((release.hash.as_str(), release.files.len()), (hash.as_str(), 1), "round {round}");
            engine.download(release.torrent, &[0]).await.unwrap();
            let mut waited = 0;
            loop {
                let progress = engine.progress(release.torrent).unwrap();
                if progress.done == progress.total {
                    break;
                }
                assert!(waited < 80, "round {round}: {} of {}, {} of {} peers", progress.done, progress.total, progress.peers, progress.found);
                waited += 1;
                tokio::time::sleep(std::time::Duration::from_millis(100)).await;
            }
            // Stopping while paused has nothing more to tell the tracker.
            if round == 1 {
                engine.set_paused(release.torrent, true).await.unwrap();
            }
            engine.remove(release.torrent, true).await.unwrap();
            let stopped = asked.lock().unwrap().iter().filter(|q| q.contains("event=stopped")).count();
            assert_eq!(stopped, round + 1, "round {round}: {:?}", asked.lock().unwrap());
        }
        engine.session.stop().await;
        seeder.stop().await;
        let _ = std::fs::remove_dir_all(root);
    }

    /// Uses a locally made torrent with no tracker, so nothing leaves the machine.
    #[tokio::test(flavor = "multi_thread")]
    async fn remembers_pauses_and_deletes_downloads() {
        let root = std::env::temp_dir().join(format!("volnastream-test-{}", std::process::id()));
        let (folder, state) = (root.join("downloads"), root.join("session"));
        std::fs::create_dir_all(&folder).unwrap();
        let video = folder.join("sample.mp4");
        std::fs::write(&video, vec![7u8; 100_000]).unwrap();
        let spawner = librqbit::spawn_utils::BlockingSpawner::new(1);
        let torrent = librqbit::create_torrent(&video, Default::default(), &spawner).await.unwrap();
        let bytes = torrent.as_bytes().unwrap().to_vec();

        let engine = Engine::start(folder.clone(), state.clone()).await.unwrap();
        let release = engine.add(bytes).await.unwrap();
        assert_eq!(release.files.len(), 1);
        assert_eq!(engine.downloads().items[0].total, 0, "nothing is selected yet");
        assert_eq!(engine.lookup(&release.hash), Some(release.torrent));
        engine.download(release.torrent, &[0]).await.unwrap();
        assert_eq!(engine.downloads().items[0].total, 100_000, "downloading without playing");
        engine.stream_url(release.torrent, 0).await.unwrap();
        engine.set_paused(release.torrent, true).await.unwrap();
        engine.session.stop().await;
        drop(engine);

        let engine = Engine::start(folder, state).await.unwrap();
        engine.stream_url(release.torrent, 0).await.unwrap();
        engine.set_paused(release.torrent, true).await.unwrap();
        let restored = engine.files(release.torrent).await.unwrap();
        assert_eq!(restored.files.len(), 1);
        let item = engine.downloads().items.remove(0);
        assert_eq!((item.state.as_str(), item.done, item.total), ("paused", 100_000, 100_000));

        engine.stream_url(item.torrent, 0).await.unwrap();
        assert_eq!(engine.downloads().items[0].state, "live", "playing resumes a paused torrent");
        let progress = engine.progress(item.torrent).unwrap();
        assert_eq!((progress.done, progress.total, progress.peers, progress.found), (100_000, 100_000, 0, 0));
        engine.remove(item.torrent, true).await.unwrap();
        assert!(engine.downloads().items.is_empty());
        assert!(!video.exists());
        assert_eq!(engine.lookup(&release.hash), None);
        engine.session.stop().await;
        let _ = std::fs::remove_dir_all(root);
    }
}
