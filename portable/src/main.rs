//! The whole app in one file. The program is unpacked into the user's AppData folder; data is
//! kept in the same places as for any other build.

#![windows_subsystem = "windows"]

use std::{env, error::Error, ffi::OsStr, fs, os::windows::ffi::OsStrExt, path::{Path, PathBuf}, process::Command, ptr};

use windows_sys::Win32::UI::WindowsAndMessaging::{MessageBoxW, MB_ICONERROR, MB_OK};

const APP: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/app.tar.zst"));
const VERSION: &str = env!("VOLNA_VERSION");

fn unpack(into: &Path) -> Result<(), Box<dyn Error>> {
    if into.join("volna_stream.exe").exists() {
        return Ok(());
    }
    // Unpacked aside first, so an interrupted run leaves nothing half done in place.
    let draft = into.with_extension(format!("partial-{}", std::process::id()));
    let _ = fs::remove_dir_all(&draft);
    fs::create_dir_all(&draft)?;
    tar::Archive::new(zstd::Decoder::new(APP)?).unpack(&draft)?;
    let _ = fs::remove_dir_all(into);
    fs::rename(&draft, into)?;
    Ok(())
}

/// Removes what earlier builds unpacked; one still running is left alone.
fn clean(versions: &Path) {
    let Ok(entries) = fs::read_dir(versions) else { return };
    for entry in entries.flatten() {
        let path = entry.path();
        // A running copy refuses to have its folder renamed away.
        if entry.file_name() != VERSION && path.is_dir() {
            let gone = path.with_extension("old");
            if fs::rename(&path, &gone).is_ok() {
                let _ = fs::remove_dir_all(gone);
            }
        }
    }
}

fn launch() -> Result<(), Box<dyn Error>> {
    let roaming = PathBuf::from(env::var_os("APPDATA").ok_or("APPDATA is not set")?);
    let versions = roaming.join("dev.volnastream").join("app");
    fs::create_dir_all(&versions).map_err(|e| format!("Cannot write to {}: {e}", versions.display()))?;
    let app = versions.join(VERSION);
    unpack(&app)?;
    clean(&versions);
    Command::new(app.join("volna_stream.exe")).args(env::args_os().skip(1)).current_dir(&app).spawn()?;
    Ok(())
}

fn wide(text: impl AsRef<OsStr>) -> Vec<u16> {
    text.as_ref().encode_wide().chain([0]).collect()
}

fn main() {
    if let Err(error) = launch() {
        let (text, title) = (wide(format!("VolnaStream could not start.\n\n{error}")), wide("VolnaStream"));
        // SAFETY: both strings are NUL-terminated and outlive the call.
        unsafe { MessageBoxW(ptr::null_mut(), text.as_ptr(), title.as_ptr(), MB_OK | MB_ICONERROR) };
    }
}
