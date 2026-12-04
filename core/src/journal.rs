//! A short record of what was asked of the torrents and how they answered, for finding out why one
//! did not run. Arguments are never written: they can hold keys and magnet links.

use std::{
    collections::HashMap,
    fs::{self, OpenOptions},
    io::Write,
    path::PathBuf,
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

use anyhow::Result;
use serde_json::Value;

/// A log longer than this is started over.
const LIMIT: u64 = 512 * 1024;

pub struct Journal {
    path: PathBuf,
    /// What each torrent was last seen doing, so that only changes are written.
    seen: Mutex<HashMap<u64, String>>,
}

impl Journal {
    pub fn open(path: PathBuf) -> Self {
        if fs::metadata(&path).is_ok_and(|m| m.len() > LIMIT) {
            let _ = fs::remove_file(&path);
        }
        let journal = Self { path, seen: Mutex::new(HashMap::new()) };
        journal.write("started");
        journal
    }

    /// A log that cannot be written is no reason to fail a command.
    pub fn write(&self, line: &str) {
        let now = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |t| t.as_secs());
        if let Some(folder) = self.path.parent() {
            let _ = fs::create_dir_all(folder);
        }
        if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&self.path) {
            let _ = writeln!(file, "{now} {line}");
        }
    }

    pub fn note(&self, command: &str, torrent: Option<u64>, outcome: &Result<Value>) {
        let on = torrent.map_or(String::new(), |t| format!(" torrent {t}"));
        match (command, outcome) {
            ("progress", Ok(progress)) => {
                let Some(torrent) = torrent else { return };
                let state = format!(
                    "{} error={} peers={} found={} receiving={}",
                    progress["state"],
                    progress["error"],
                    progress["peers"] != 0,
                    progress["found"] != 0,
                    progress["down_speed"] != 0,
                );
                let changed = self.seen.lock().is_ok_and(|mut seen| seen.insert(torrent, state.clone()).as_ref() != Some(&state));
                if changed {
                    let (peers, found) = (&progress["peers"], &progress["found"]);
                    self.write(&format!(
                        "torrent {torrent} is {state} done={}/{} connected={peers} of {found}",
                        progress["done"], progress["total"]
                    ));
                }
            }
            ("add_magnet" | "files", Ok(release)) => self.write(&format!("{command} gave torrent {}", release["torrent"])),
            ("download" | "stream_url" | "set_paused" | "remove", Ok(_)) => {
                if command == "remove" {
                    if let (Some(torrent), Ok(mut seen)) = (torrent, self.seen.lock()) {
                        seen.remove(&torrent);
                    }
                }
                self.write(&format!("{command}{on} done"));
            }
            // Asked every second or so; a torrent that is gone would fill the log.
            ("progress", Err(_)) => {}
            (_, Err(error)) => self.write(&format!("{command}{on} failed: {error:#}")),
            _ => {}
        }
    }
}
