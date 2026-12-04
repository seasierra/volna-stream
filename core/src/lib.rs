//! The app's backend: the movie database, magnet lists, the torrent session and saved settings.
//!
//! The interface loads this as a library, calls `volna_start` once, and from then on
//! talks to it over a loopback HTTP address that only it knows.

mod api;
mod catalog;
mod journal;
mod magnets;
mod secret;
mod settings;
mod swarm;
mod torrent;

use std::{
    ffi::{c_char, CStr, CString},
    sync::OnceLock,
};

use anyhow::{Context, Result};
use tokio::runtime::Runtime;

/// A random path segment keeps other local programs and web pages from guessing addresses.
fn token() -> Result<String> {
    let mut random = [0u8; 16];
    getrandom::fill(&mut random).map_err(|e| anyhow::anyhow!("no random numbers: {e}"))?;
    Ok(random.iter().map(|b| format!("{b:02x}")).collect())
}

static STARTED: OnceLock<Result<(Runtime, String), String>> = OnceLock::new();

fn start(options: &CStr) -> Result<(Runtime, String)> {
    let options = serde_json::from_slice(options.to_bytes()).context("invalid start options")?;
    let runtime = Runtime::new()?;
    let base = runtime.block_on(api::serve(options))?;
    Ok((runtime, base))
}

/// Starts the backend, once per process; later calls return the same address.
/// `options` is JSON: `{"data_dir": "...", "settings_path": "..."}`.
/// Returns JSON, `{"base": "http://..."}` or `{"error": "..."}`, to be released with `volna_free`.
///
/// # Safety
/// `options` must point to a NUL-terminated string.
#[no_mangle]
pub unsafe extern "C" fn volna_start(options: *const c_char) -> *mut c_char {
    // SAFETY: promised by the caller.
    let options = unsafe { CStr::from_ptr(options) };
    let answer = match STARTED.get_or_init(|| start(options).map_err(|e| format!("{e:#}"))) {
        Ok((_, base)) => serde_json::json!({ "base": base }),
        Err(error) => serde_json::json!({ "error": error }),
    };
    // JSON escapes control characters, so there is no NUL inside.
    CString::new(answer.to_string()).unwrap_or_default().into_raw()
}

/// # Safety
/// `text` must come from `volna_start` and be released only once.
#[no_mangle]
pub unsafe extern "C" fn volna_free(text: *mut c_char) {
    if !text.is_null() {
        // SAFETY: promised by the caller.
        drop(unsafe { CString::from_raw(text) });
    }
}
