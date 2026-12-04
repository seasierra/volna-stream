//! The magnet links there are for a title: RuTracker's torrents as Torrentio lists them by IMDb id.

use std::{cmp::Reverse, collections::HashSet, time::Duration};

use anyhow::{bail, Context, Result};
use serde::Serialize;
use serde_json::Value;
use url::form_urlencoded::byte_serialize;

const API: &str = "https://torrentio.strem.fun/providers=rutracker/stream";
const TRIES: u32 = 3;

#[derive(Serialize, Debug)]
pub struct Offer {
    /// The torrent's info hash, in lower case.
    pub hash: String,
    pub title: String,
    /// The wanted video's name, in a torrent that holds several.
    pub filename: Option<String>,
    /// Its place among the torrent's files.
    pub file: Option<u64>,
    /// `4k`, `1080p` and the like, or empty.
    pub quality: String,
    pub seeders: Option<u64>,
    /// Bytes of the wanted video.
    pub size: Option<u64>,
    pub magnet: String,
}

#[derive(Default)]
pub struct Torrentio {
    client: reqwest::Client,
}

/// Where a movie's torrents are listed, or those of one episode, given as season and episode.
fn address(imdb: &str, episode: Option<(u64, u64)>) -> Result<String> {
    let digits = imdb.strip_prefix("tt").unwrap_or_default();
    if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
        bail!("{imdb} is not an IMDb id");
    }
    Ok(match episode {
        Some((season, episode)) => format!("{API}/series/{imdb}:{season}:{episode}.json"),
        None => format!("{API}/movie/{imdb}.json"),
    })
}

/// The number written after `mark`, and what follows it.
fn after(text: &str, mark: char) -> Option<(&str, &str)> {
    let rest = text.split_once(mark)?.1.trim_start();
    let end = rest.find(|c: char| !c.is_ascii_digit() && c != '.').unwrap_or(rest.len());
    (end > 0).then(|| rest.split_at(end))
}

fn bytes(text: &str) -> Option<u64> {
    let (number, rest) = after(text, '💾')?;
    let power = match rest.trim_start().get(..2)? {
        "KB" => 1,
        "MB" => 2,
        "GB" => 3,
        "TB" => 4,
        _ => return None,
    };
    Some((number.parse::<f64>().ok()? * 1024_f64.powi(power)).round() as u64)
}

fn offer(stream: &Value) -> Option<Offer> {
    let hash = stream["infoHash"].as_str().filter(|h| h.len() == 40 && h.bytes().all(|b| b.is_ascii_hexdigit()))?.to_ascii_lowercase();
    // The torrent's name, then the video's if it is one of several, then the numbers.
    let text = stream["title"].as_str().unwrap_or_default();
    let mut lines = text.lines();
    let title = lines.next().filter(|l| !l.is_empty()).unwrap_or("Unnamed torrent").to_owned();
    let filename = lines.next().filter(|l| !l.contains('👤')).map(str::to_owned);
    let mut magnet = format!("magnet:?xt=urn:btih:{hash}&dn={}", byte_serialize(title.as_bytes()).collect::<String>());
    for tracker in stream["sources"].as_array().into_iter().flatten().filter_map(|s| s.as_str()?.strip_prefix("tracker:")) {
        magnet.push_str("&tr=");
        magnet.extend(byte_serialize(tracker.as_bytes()));
    }
    Some(Offer {
        filename,
        file: stream["fileIdx"].as_u64(),
        quality: stream["name"].as_str().and_then(|n| n.split_once('\n')).map_or_else(String::new, |(_, q)| q.replace('\n', " ")),
        seeders: after(text, '👤').and_then(|(number, _)| number.parse().ok()),
        size: bytes(text),
        hash,
        title,
        magnet,
    })
}

/// One entry for each torrent, the best seeded first.
fn offers(answer: &Value) -> Vec<Offer> {
    let mut seen = HashSet::new();
    let streams = answer["streams"].as_array().into_iter().flatten();
    let mut found: Vec<_> = streams.filter_map(offer).filter(|o| seen.insert(o.hash.clone())).collect();
    found.sort_by_key(|o| Reverse(o.seeders));
    found
}

impl Torrentio {
    pub async fn find(&self, imdb: &str, episode: Option<(u64, u64)>) -> Result<Vec<Offer>> {
        let url = address(imdb, episode)?;
        let mut attempt = 1;
        loop {
            let request = self.client.get(&url).header("user-agent", "VolnaStream").timeout(Duration::from_secs(20));
            let (problem, passing) = match request.send().await {
                Ok(response) if response.status().is_success() => {
                    let body = response.bytes().await.context("Torrentio's answer was cut short")?;
                    return Ok(offers(&serde_json::from_slice(&body).context("Torrentio sent something unreadable")?));
                }
                Ok(response) => {
                    let status = response.status();
                    (anyhow::anyhow!("Torrentio answered {status}"), status.as_u16() == 429 || status.is_server_error())
                }
                Err(error) => (anyhow::Error::new(error.without_url()).context("Torrentio could not be reached"), true),
            };
            if !passing || attempt == TRIES {
                return Err(problem);
            }
            tokio::time::sleep(Duration::from_secs(attempt.into())).await;
            attempt += 1;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn asks_by_imdb_id() {
        assert_eq!(address("tt0133093", None).unwrap(), format!("{API}/movie/tt0133093.json"));
        assert_eq!(address("tt0903747", Some((1, 2))).unwrap(), format!("{API}/series/tt0903747:1:2.json"));
        for wrong in ["", "tt", "0133093", "tt1/../x"] {
            assert!(address(wrong, None).is_err(), "{wrong}");
        }
    }

    #[test]
    fn reads_the_list() {
        let found = offers(&json!({ "streams": [
            { "name": "Torrentio\n1080p", "title": "A Film [1080p]\n👤 3 💾 1.5 GB ⚙️ Rutracker", "infoHash": "A".repeat(40) },
            { "name": "Torrentio\n4k", "title": "A Series / Season 1\nEpisode 2.mkv\n👤 53 💾 700 MB ⚙️ Rutracker\n🇬🇧", "infoHash": "b".repeat(40),
              "fileIdx": 1, "sources": ["tracker:http://t.test/ann?magnet", "dht:abc"] },
            { "title": "Again", "infoHash": "a".repeat(40) },
            { "title": "No torrent", "url": "https://example.test" },
        ] }));
        assert_eq!(found.len(), 2);
        let series = &found[0];
        assert_eq!((series.title.as_str(), series.filename.as_deref(), series.file), ("A Series / Season 1", Some("Episode 2.mkv"), Some(1)));
        assert_eq!((series.quality.as_str(), series.seeders, series.size), ("4k", Some(53), Some(700 * 1024 * 1024)));
        assert_eq!(series.magnet, format!("magnet:?xt=urn:btih:{}&dn=A+Series+%2F+Season+1&tr=http%3A%2F%2Ft.test%2Fann%3Fmagnet", "b".repeat(40)));
        let film = &found[1];
        assert_eq!((film.hash.clone(), film.filename.as_deref(), film.file), ("a".repeat(40), None, None));
        assert_eq!((film.seeders, film.size), (Some(3), Some(1_610_612_736)));
    }

    /// Asks the real service.
    #[tokio::test]
    #[ignore = "needs the network"]
    async fn finds_a_well_known_film_and_episode() {
        let source = Torrentio::default();
        for (imdb, episode) in [("tt0133093", None), ("tt0903747", Some((1, 2)))] {
            let found = source.find(imdb, episode).await.unwrap();
            assert!(!found.is_empty(), "{imdb}");
            for offer in &found {
                librqbit::Magnet::parse(&offer.magnet).unwrap();
            }
            println!("{imdb}: {} torrents, first: {:?}", found.len(), found[0]);
        }
    }
}
