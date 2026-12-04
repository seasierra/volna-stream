//! The user's own choices (sections and recent searches), kept as a file in the roaming AppData folder.

use std::{fs, io::ErrorKind, path::Path};

use anyhow::{Context, Result};
use serde_json::Value;

/// `None` when nothing has been saved yet. A damaged file is set aside rather than overwritten.
pub fn load(path: &Path) -> Result<Option<Value>> {
    let bytes = match fs::read(path) {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error).context("could not read the settings"),
    };
    match serde_json::from_slice(&bytes) {
        Ok(value) => Ok(Some(value)),
        Err(_) => {
            fs::rename(path, path.with_extension("damaged.json"))?;
            Ok(None)
        }
    }
}

/// Written beside the file first, so an interrupted save leaves the old one whole.
pub fn save(path: &Path, value: &Value) -> Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let draft = path.with_extension("tmp");
    fs::write(&draft, serde_json::to_vec_pretty(value)?)?;
    fs::rename(draft, path).context("could not save the settings")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_settings() {
        let root = std::env::temp_dir().join(format!("volnastream-test-settings-{}", std::process::id()));
        let path = root.join("settings.json");
        assert_eq!(load(&path).unwrap(), None);
        for query in ["first", "second"] {
            let value = serde_json::json!({ "recent": [query], "sections": [] });
            save(&path, &value).unwrap();
            assert_eq!(load(&path).unwrap(), Some(value));
        }
        fs::write(&path, "not json").unwrap();
        assert_eq!(load(&path).unwrap(), None);
        assert!(root.join("settings.damaged.json").exists());
        let _ = fs::remove_dir_all(root);
    }
}
