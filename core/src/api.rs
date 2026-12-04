//! The commands the interface calls: `POST <base>/<command>` with a JSON object of arguments.

use std::{path::PathBuf, sync::Arc};

use anyhow::{bail, Result};
use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::post,
    Json, Router,
};
use serde::{de::DeserializeOwned, Deserialize};
use serde_json::{json, Value};
use tokio::sync::{Mutex, OnceCell};

use crate::{catalog::Catalog, journal::Journal, magnets::Torrentio, secret, settings, torrent};

#[derive(Deserialize)]
pub struct Options {
    /// Where downloads and the torrent session are kept.
    pub data_dir: PathBuf,
    pub settings_path: PathBuf,
}

struct App {
    options: Options,
    engine: OnceCell<torrent::Engine>,
    catalog: Catalog,
    torrentio: Torrentio,
    /// Saves happen one at a time.
    saving: Mutex<()>,
    journal: Journal,
}

impl App {
    fn key_file(&self) -> PathBuf {
        self.options.data_dir.join("tmdb.dat")
    }

    fn key(&self) -> Result<String> {
        let key = secret::load(&self.key_file())?;
        if key.is_empty() {
            bail!("Add your TMDB API key to search.");
        }
        Ok(key)
    }

    async fn engine(&self) -> Result<&torrent::Engine> {
        let data = &self.options.data_dir;
        self.engine
            .get_or_try_init(|| torrent::Engine::start(data.join("downloads"), data.join("session")))
            .await
    }
}

fn args<T: DeserializeOwned>(value: Value) -> Result<T> {
    Ok(serde_json::from_value(value)?)
}

#[derive(Deserialize)]
struct Key {
    key: String,
}

#[derive(Deserialize)]
struct Language {
    language: String,
}

#[derive(Deserialize)]
struct Search {
    query: String,
    section: Option<String>,
    sort: String,
    page: Option<u64>,
    language: String,
}

#[derive(Deserialize)]
struct Wanting {
    kind: String,
    id: u64,
    language: String,
}

#[derive(Deserialize)]
struct Title {
    imdb: String,
    /// Both are given for a series.
    season: Option<u64>,
    episode: Option<u64>,
}

#[derive(Deserialize)]
struct Magnet {
    magnet: String,
}

#[derive(Deserialize)]
struct Torrent {
    torrent: usize,
}

#[derive(Deserialize)]
struct File {
    torrent: usize,
    file: usize,
}

#[derive(Deserialize)]
struct Wanted {
    torrent: usize,
    files: Vec<usize>,
}

#[derive(Deserialize)]
struct Hash {
    hash: String,
}

#[derive(Deserialize)]
struct Pause {
    torrent: usize,
    paused: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Remove {
    torrent: usize,
    delete_files: bool,
}

#[derive(Deserialize)]
struct Save {
    settings: Value,
}

async fn run(app: &App, command: &str, body: Value) -> Result<Value> {
    Ok(match command {
        "has_key" => json!(!secret::load(&app.key_file())?.is_empty()),
        "save_key" => {
            let key = args::<Key>(body)?.key.trim().to_owned();
            if key.is_empty() {
                bail!("The key is empty.");
            }
            // Only a key TMDB accepts is kept.
            app.catalog.check(&key).await?;
            let _one = app.saving.lock().await;
            json!(secret::save(&app.key_file(), &key)?)
        }
        "sections" => json!(app.catalog.sections(&app.key()?, &args::<Language>(body)?.language).await?),
        "search" => {
            let a: Search = args(body)?;
            let page = a.page.unwrap_or(1);
            json!(app.catalog.search(&app.key()?, &a.query, a.section.as_deref(), &a.sort, page, &a.language).await?)
        }
        "title" => {
            let a: Wanting = args(body)?;
            json!(app.catalog.title(&app.key()?, &a.kind, a.id, &a.language).await?)
        }
        "magnets" => {
            let a: Title = args(body)?;
            json!(app.torrentio.find(&a.imdb, a.season.zip(a.episode)).await?)
        }
        "add_magnet" => json!(app.engine().await?.add_magnet(&args::<Magnet>(body)?.magnet).await?),
        "stream_url" => {
            let a: File = args(body)?;
            json!(app.engine().await?.stream_url(a.torrent, a.file).await?)
        }
        "download" => {
            let a: Wanted = args(body)?;
            json!(app.engine().await?.download(a.torrent, &a.files).await?)
        }
        "lookup" => json!(app.engine().await?.lookup(&args::<Hash>(body)?.hash)),
        "progress" => json!(app.engine().await?.progress(args::<Torrent>(body)?.torrent)?),
        "downloads" => json!(app.engine().await?.downloads()),
        "files" => json!(app.engine().await?.files(args::<Torrent>(body)?.torrent).await?),
        "set_paused" => {
            let a: Pause = args(body)?;
            json!(app.engine().await?.set_paused(a.torrent, a.paused).await?)
        }
        "remove" => {
            let a: Remove = args(body)?;
            json!(app.engine().await?.remove(a.torrent, a.delete_files).await?)
        }
        "load_settings" => json!(settings::load(&app.options.settings_path)?),
        "save_settings" => {
            let a: Save = args(body)?;
            let _one = app.saving.lock().await;
            json!(settings::save(&app.options.settings_path, &a.settings)?)
        }
        _ => bail!("unknown command {command}"),
    })
}

async fn handle(
    State((app, token)): State<(Arc<App>, Arc<str>)>,
    Path((given, command)): Path<(String, String)>,
    Json(body): Json<Value>,
) -> Response {
    if given.as_str() != &*token {
        return StatusCode::NOT_FOUND.into_response();
    }
    let torrent = body.get("torrent").and_then(Value::as_u64);
    let outcome = run(&app, &command, body).await;
    app.journal.note(&command, torrent, &outcome);
    match outcome {
        Ok(value) => Json(value).into_response(),
        Err(error) => (StatusCode::INTERNAL_SERVER_ERROR, format!("{error:#}")).into_response(),
    }
}

/// Serves the commands on a loopback port and returns the base address.
pub async fn serve(options: Options) -> Result<String> {
    let journal = Journal::open(options.data_dir.join("torrents.log"));
    let app = Arc::new(App { options, engine: OnceCell::new(), catalog: Catalog::default(), torrentio: Torrentio::default(), saving: Mutex::new(()), journal });
    let token = crate::token()?;
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
    let base = format!("http://{}/{token}", listener.local_addr()?);
    let router = Router::new()
        .route("/{token}/{command}", post(handle))
        .with_state((app.clone(), Arc::<str>::from(token)));
    tokio::spawn(async move {
        if let Err(error) = axum::serve(listener, router).await {
            eprintln!("command server stopped: {error}");
        }
    });
    // Start right away so remembered torrents resume without waiting for a click.
    tokio::spawn(async move {
        if let Err(error) = app.engine().await {
            app.journal.write(&format!("could not start the torrent engine: {error:#}"));
        }
    });
    Ok(base)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test(flavor = "multi_thread")]
    async fn answers_commands_on_its_secret_address() {
        let root = std::env::temp_dir().join(format!("volna-core-test-api-{}", std::process::id()));
        let base = serve(Options { data_dir: root.join("data"), settings_path: root.join("settings.json") })
            .await
            .unwrap();
        let client = reqwest::Client::new();
        let call = |url: String, body: Value| {
            let request = client.post(url).header("content-type", "application/json").body(body.to_string());
            async move {
                let response = request.send().await.unwrap();
                (response.status().as_u16(), response.text().await.unwrap())
            }
        };
        let saved = json!({ "recent": ["one"] });
        assert_eq!(call(format!("{base}/load_settings"), json!({})).await, (200, "null".into()));
        assert_eq!(call(format!("{base}/save_settings"), json!({ "settings": saved })).await.0, 200);
        assert_eq!(call(format!("{base}/load_settings"), json!({})).await, (200, saved.to_string()));
        let (status, text) = call(format!("{base}/downloads"), json!({})).await;
        assert_eq!(status, 200, "{text}");
        assert_eq!(call(format!("{base}/nothing"), json!({})).await.0, 500);
        let wrong = format!("{}/0000/downloads", base.rsplit_once('/').unwrap().0);
        assert_eq!(call(wrong, json!({})).await.0, 404);
        let log = std::fs::read_to_string(root.join("data").join("torrents.log")).unwrap();
        assert!(log.contains("nothing failed: unknown command nothing"), "{log}");
        let _ = std::fs::remove_dir_all(root);
    }
}
