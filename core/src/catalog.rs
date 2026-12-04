//! The movie and series database: The Movie Database (themoviedb.org), read with the user's own key.

use std::{
    collections::HashMap,
    sync::Mutex,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use anyhow::{bail, Context, Result};
use serde::Serialize;
use serde_json::Value;
use url::Url;

const API: &str = "https://api.themoviedb.org/3";
const IMAGES: &str = "https://image.tmdb.org/t/p/";
/// TMDB serves no pages past this one.
const LAST_PAGE: u64 = 500;
const SHOTS: usize = 12;
const CAST: usize = 8;

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub enum Kind {
    Movie,
    Tv,
}

impl Kind {
    fn parse(text: &str) -> Option<Self> {
        match text {
            "movie" => Some(Self::Movie),
            "tv" => Some(Self::Tv),
            _ => None,
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::Movie => "movie",
            Self::Tv => "tv",
        }
    }
}

#[derive(Serialize, Debug, Clone)]
pub struct Section {
    /// `movie`, `tv`, or one of them and a genre number, as in `movie:18`.
    pub id: String,
    pub name: String,
    pub sub: bool,
}

#[derive(Serialize, Debug)]
pub struct Item {
    pub kind: &'static str,
    pub id: u64,
    pub title: String,
    /// The title as first released, when it differs.
    pub original: Option<String>,
    /// `2024-03-01`, or empty.
    pub date: String,
    pub rating: f64,
    pub votes: u64,
    pub genres: Vec<String>,
    pub poster: Option<String>,
    #[serde(skip)]
    popularity: f64,
}

#[derive(Serialize)]
pub struct Page {
    pub items: Vec<Item>,
    pub next: Option<u64>,
}

#[derive(Serialize)]
pub struct Season {
    pub number: u64,
    pub name: String,
    pub episodes: u64,
    pub date: String,
}

#[derive(Serialize)]
pub struct Info {
    pub item: Item,
    /// `tt0133093`, when TMDB knows it.
    pub imdb: Option<String>,
    pub tagline: String,
    pub overview: String,
    /// Minutes, for a movie.
    pub runtime: u64,
    pub seasons: Vec<Season>,
    pub episodes: u64,
    /// Who directed a movie or created a series.
    pub makers: Vec<String>,
    pub cast: Vec<String>,
    pub backdrop: Option<String>,
    pub shots: Vec<String>,
}

type Genres = Vec<(u64, String)>;

#[derive(Default)]
pub struct Catalog {
    client: reqwest::Client,
    /// Genre names by kind and language, asked for once.
    genres: Mutex<HashMap<(Kind, String), Genres>>,
}

fn text(value: &Value) -> String {
    value.as_str().unwrap_or_default().to_owned()
}

fn list(value: &Value) -> &[Value] {
    value.as_array().map_or(&[], Vec::as_slice)
}

fn image(path: &Value, size: &str) -> Option<String> {
    path.as_str().filter(|p| !p.is_empty()).map(|p| format!("{IMAGES}{size}{p}"))
}

fn names<'a>(people: impl Iterator<Item = &'a Value>) -> Vec<String> {
    people.map(|p| text(&p["name"])).filter(|n| !n.is_empty()).collect()
}

fn genre_list(answer: &Value) -> Genres {
    list(&answer["genres"]).iter().filter_map(|g| Some((g["id"].as_u64()?, text(&g["name"])))).collect()
}

/// A movie or series as TMDB lists it. `kind` is `None` in mixed lists, which say it themselves
/// and also hold people.
fn item(value: &Value, kind: Option<Kind>, genres: &HashMap<Kind, Genres>) -> Option<Item> {
    let kind = kind.or_else(|| Kind::parse(value["media_type"].as_str()?))?;
    let (title, original, date) = match kind {
        Kind::Movie => ("title", "original_title", "release_date"),
        Kind::Tv => ("name", "original_name", "first_air_date"),
    };
    let title = text(&value[title]);
    if title.is_empty() {
        return None;
    }
    let known = genres.get(&kind);
    let named = |id: u64| known?.iter().find(|(g, _)| *g == id).map(|(_, name)| name.clone());
    // A list carries genre numbers; a single title carries the names.
    let mut own: Vec<String> = genre_list(value).into_iter().map(|(_, name)| name).collect();
    own.extend(list(&value["genre_ids"]).iter().filter_map(Value::as_u64).filter_map(named));
    Some(Item {
        kind: kind.name(),
        id: value["id"].as_u64()?,
        original: Some(text(&value[original])).filter(|o| !o.is_empty() && *o != title),
        title,
        date: text(&value[date]),
        rating: value["vote_average"].as_f64().unwrap_or_default(),
        votes: value["vote_count"].as_u64().unwrap_or_default(),
        genres: own,
        poster: image(&value["poster_path"], "w342"),
        popularity: value["popularity"].as_f64().unwrap_or_default(),
    })
}

/// `popular` keeps the order TMDB ranked a text search in.
fn order(items: &mut [Item], sort: &str, searching: bool) {
    match sort {
        "newest" => items.sort_by(|a, b| b.date.cmp(&a.date)),
        "rated" => items.sort_by(|a, b| b.rating.total_cmp(&a.rating)),
        "title" => items.sort_by_key(|i| i.title.to_lowercase()),
        _ if !searching => items.sort_by(|a, b| b.popularity.total_cmp(&a.popularity)),
        _ => {}
    }
}

/// The date this many days after 1 January 1970, as `2024-03-01`.
fn date(days: i64) -> String {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let day_of_era = z.rem_euclid(146_097);
    let year_of_era = (day_of_era - day_of_era / 1460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let shifted = (5 * day_of_year + 2) / 153;
    let day = day_of_year - (153 * shifted + 2) / 5 + 1;
    let month = if shifted < 10 { shifted + 3 } else { shifted - 9 };
    let year = year_of_era + era * 400 + i64::from(month <= 2);
    format!("{year:04}-{month:02}-{day:02}")
}

fn today() -> String {
    date(SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |t| (t.as_secs() / 86_400) as i64))
}

/// How TMDB is asked to list one kind in the chosen order.
fn discovery(kind: Kind, sort: &str, genre: Option<&str>, today: &str) -> Vec<(&'static str, String)> {
    let (released, by_title) = match kind {
        Kind::Movie => ("primary_release_date", "title.asc"),
        Kind::Tv => ("first_air_date", "name.asc"),
    };
    let mut wanted = vec![("include_adult", "false".to_owned())];
    match sort {
        "newest" => {
            wanted.push(("sort_by", format!("{released}.desc")));
            // Not yet released, or never rated by anyone, is left out.
            wanted.push((if kind == Kind::Movie { "primary_release_date.lte" } else { "first_air_date.lte" }, today.to_owned()));
            wanted.push(("vote_count.gte", "5".to_owned()));
        }
        "rated" => {
            wanted.push(("sort_by", "vote_average.desc".to_owned()));
            wanted.push(("vote_count.gte", "300".to_owned()));
        }
        "title" => {
            wanted.push(("sort_by", by_title.to_owned()));
            wanted.push(("vote_count.gte", "50".to_owned()));
        }
        _ => wanted.push(("sort_by", "popularity.desc".to_owned())),
    }
    if let Some(genre) = genre {
        wanted.push(("with_genres", genre.to_owned()));
    }
    wanted
}

fn info(value: &Value, kind: Kind) -> Result<Info> {
    let item = item(value, Some(kind), &HashMap::new()).context("TMDB sent no such title")?;
    let crew = list(&value["credits"]["crew"]);
    Ok(Info {
        item,
        imdb: value["external_ids"]["imdb_id"].as_str().filter(|i| !i.is_empty()).map(str::to_owned),
        tagline: text(&value["tagline"]),
        overview: text(&value["overview"]),
        runtime: value["runtime"].as_u64().unwrap_or_default(),
        seasons: list(&value["seasons"])
            .iter()
            .map(|s| Season { number: s["season_number"].as_u64().unwrap_or_default(), name: text(&s["name"]), episodes: s["episode_count"].as_u64().unwrap_or_default(), date: text(&s["air_date"]) })
            .collect(),
        episodes: value["number_of_episodes"].as_u64().unwrap_or_default(),
        makers: match kind {
            Kind::Movie => names(crew.iter().filter(|p| p["job"] == "Director")),
            Kind::Tv => names(list(&value["created_by"]).iter()),
        },
        cast: names(list(&value["credits"]["cast"]).iter().take(CAST)),
        backdrop: image(&value["backdrop_path"], "w780"),
        shots: list(&value["images"]["backdrops"]).iter().filter_map(|i| image(&i["file_path"], "w780")).take(SHOTS).collect(),
    })
}

impl Catalog {
    /// Errors never carry the address, which can hold the key.
    async fn get(&self, key: &str, path: &str, wanted: &[(&str, String)]) -> Result<Value> {
        let mut url = Url::parse(&format!("{API}/{path}"))?;
        url.query_pairs_mut().extend_pairs(wanted);
        // TMDB hands out two kinds of key: a long token sent in a header, and a short one in the address.
        let token = key.starts_with("eyJ");
        if !token {
            url.query_pairs_mut().append_pair("api_key", key);
        }
        let mut request = self.client.get(url).header("accept", "application/json").timeout(Duration::from_secs(20));
        if token {
            request = request.header("authorization", format!("Bearer {key}"));
        }
        let response = request.send().await.map_err(|e| e.without_url()).context("TMDB could not be reached")?;
        let status = response.status();
        if status.as_u16() == 401 {
            bail!("TMDB refused the API key. Check it and enter it again.");
        }
        if !status.is_success() {
            bail!("TMDB answered {status}");
        }
        let body = response.bytes().await.map_err(|e| e.without_url()).context("TMDB's answer was cut short")?;
        serde_json::from_slice(&body).context("TMDB sent something unreadable")
    }

    /// Fails unless TMDB accepts the key.
    pub async fn check(&self, key: &str) -> Result<()> {
        self.get(key, "authentication", &[]).await.map(drop)
    }

    async fn genres(&self, key: &str, kind: Kind, language: &str) -> Result<Genres> {
        let wanted = (kind, language.to_owned());
        if let Some(known) = self.genres.lock().ok().and_then(|g| g.get(&wanted).cloned()) {
            return Ok(known);
        }
        let answer = self.get(key, &format!("genre/{}/list", kind.name()), &[("language", language.to_owned())]).await?;
        let found = genre_list(&answer);
        if let Ok(mut genres) = self.genres.lock() {
            genres.insert(wanted, found.clone());
        }
        Ok(found)
    }

    /// Movies and series, each followed by its genres.
    pub async fn sections(&self, key: &str, language: &str) -> Result<Vec<Section>> {
        let mut sections = Vec::new();
        for (kind, name) in [(Kind::Movie, "Movies"), (Kind::Tv, "Series")] {
            sections.push(Section { id: kind.name().into(), name: name.into(), sub: false });
            let genres = self.genres(key, kind, language).await?;
            sections.extend(genres.into_iter().map(|(id, name)| Section { id: format!("{}:{id}", kind.name()), name, sub: true }));
        }
        Ok(sections)
    }

    /// Titles matching `query`, or, without one, a listing of the section.
    pub async fn search(&self, key: &str, query: &str, section: Option<&str>, sort: &str, page: u64, language: &str) -> Result<Page> {
        let (kind, genre) = match section {
            Some(id) => {
                let (kind, genre) = id.split_once(':').map_or((id, None), |(k, g)| (k, Some(g)));
                (Some(Kind::parse(kind).context("unknown section")?), genre)
            }
            None => (None, None),
        };
        let mut genres = HashMap::new();
        for each in [Kind::Movie, Kind::Tv] {
            genres.insert(each, self.genres(key, each, language).await?);
        }
        let paged = [("language", language.to_owned()), ("page", page.to_string())];
        let mut items = Vec::new();
        let mut pages = 0;
        let query = query.trim();
        if query.is_empty() {
            let today = today();
            for each in kind.map_or(vec![Kind::Movie, Kind::Tv], |k| vec![k]) {
                let mut wanted = discovery(each, sort, genre, &today);
                wanted.extend(paged.clone());
                let answer = self.get(key, &format!("discover/{}", each.name()), &wanted).await?;
                pages = pages.max(answer["total_pages"].as_u64().unwrap_or_default());
                items.extend(list(&answer["results"]).iter().filter_map(|v| item(v, Some(each), &genres)));
            }
        } else {
            let mut wanted = vec![("query", query.to_owned()), ("include_adult", "false".to_owned())];
            wanted.extend(paged);
            let answer = self.get(key, &format!("search/{}", kind.map_or("multi", Kind::name)), &wanted).await?;
            pages = answer["total_pages"].as_u64().unwrap_or_default();
            // A text search takes no genre, so the page is narrowed here.
            let genre: Option<u64> = genre.and_then(|g| g.parse().ok());
            let fits = |v: &&Value| genre.is_none_or(|g| list(&v["genre_ids"]).iter().any(|i| i.as_u64() == Some(g)));
            items.extend(list(&answer["results"]).iter().filter(fits).filter_map(|v| item(v, kind, &genres)));
        }
        order(&mut items, sort, !query.is_empty());
        Ok(Page { items, next: (page < pages.min(LAST_PAGE)).then_some(page + 1) })
    }

    /// Everything shown about one title.
    pub async fn title(&self, key: &str, kind: &str, id: u64, language: &str) -> Result<Info> {
        let kind = Kind::parse(kind).context("unknown kind of title")?;
        let short = language.split('-').next().unwrap_or("en");
        let wanted = [
            ("language", language.to_owned()),
            ("append_to_response", "credits,images,external_ids".to_owned()),
            ("include_image_language", format!("{short},en,null")),
        ];
        info(&self.get(key, &format!("{}/{id}", kind.name()), &wanted).await?, kind)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn reads_a_mixed_list() {
        let genres = HashMap::from([(Kind::Movie, vec![(18, "Drama".to_owned())]), (Kind::Tv, vec![(35, "Comedy".to_owned())])]);
        let listed = [
            json!({ "media_type": "movie", "id": 1, "title": "A Film", "original_title": "Un film", "release_date": "2020-05-01",
                    "vote_average": 7.5, "vote_count": 12, "genre_ids": [18, 99], "poster_path": "/a.jpg" }),
            json!({ "media_type": "person", "id": 2, "name": "Somebody" }),
            json!({ "media_type": "tv", "id": 3, "name": "A Series", "original_name": "A Series", "genre_ids": [35] }),
        ];
        let items: Vec<_> = listed.iter().filter_map(|v| item(v, None, &genres)).collect();
        assert_eq!(items.len(), 2);
        let film = &items[0];
        assert_eq!((film.kind, film.title.as_str(), film.original.as_deref()), ("movie", "A Film", Some("Un film")));
        assert_eq!((film.date.as_str(), film.rating, film.votes), ("2020-05-01", 7.5, 12));
        assert_eq!(film.genres, ["Drama"]);
        assert_eq!(film.poster.as_deref(), Some("https://image.tmdb.org/t/p/w342/a.jpg"));
        assert_eq!((items[1].kind, items[1].original.as_deref(), items[1].poster.as_deref()), ("tv", None, None));
    }

    #[test]
    fn reads_a_title_page() {
        let film = info(
            &json!({ "id": 1, "title": "A Film", "runtime": 125, "external_ids": { "imdb_id": "tt0000001" }, "overview": "About it.", "genres": [{ "id": 18, "name": "Drama" }],
                     "credits": { "crew": [{ "job": "Director", "name": "D" }, { "job": "Editor", "name": "E" }], "cast": [{ "name": "C" }] },
                     "images": { "backdrops": [{ "file_path": "/b.jpg" }] } }),
            Kind::Movie,
        )
        .unwrap();
        assert_eq!((film.runtime, film.overview.as_str(), film.imdb.as_deref()), (125, "About it.", Some("tt0000001")));
        assert_eq!((film.item.genres, film.makers, film.cast), (vec!["Drama".to_owned()], vec!["D".to_owned()], vec!["C".to_owned()]));
        assert_eq!(film.shots, ["https://image.tmdb.org/t/p/w780/b.jpg"]);
        let series = info(
            &json!({ "id": 3, "name": "A Series", "number_of_episodes": 8, "created_by": [{ "name": "M" }],
                     "seasons": [{ "season_number": 1, "name": "Season 1", "episode_count": 8, "air_date": "2021-01-01" }] }),
            Kind::Tv,
        )
        .unwrap();
        assert_eq!((series.episodes, series.seasons.len(), series.seasons[0].episodes), (8, 1, 8));
        assert_eq!((series.seasons[0].number, series.imdb), (1, None));
        assert_eq!(series.makers, ["M"]);
    }

    #[test]
    fn asks_for_the_chosen_order() {
        let newest = discovery(Kind::Tv, "newest", Some("35"), "2024-03-01");
        assert!(newest.contains(&("sort_by", "first_air_date.desc".to_owned())));
        assert!(newest.contains(&("first_air_date.lte", "2024-03-01".to_owned())));
        assert!(newest.contains(&("with_genres", "35".to_owned())));
        assert!(discovery(Kind::Movie, "popular", None, "").contains(&("sort_by", "popularity.desc".to_owned())));
    }

    #[test]
    fn counts_days_as_dates() {
        for (days, expected) in [(0, "1970-01-01"), (59, "1970-03-01"), (11_016, "2000-02-29"), (20_790, "2026-12-03")] {
            assert_eq!(date(days), expected);
        }
    }
}
