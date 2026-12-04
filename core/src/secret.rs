//! The user's TMDB API key, kept between runs and encrypted by Windows for the current user.

use std::{fs, io::ErrorKind, path::Path, ptr};

use anyhow::{bail, Context, Result};
use windows_sys::Win32::{
    Foundation::LocalFree,
    Security::Cryptography::{CryptProtectData, CryptUnprotectData, CRYPTPROTECT_UI_FORBIDDEN, CRYPT_INTEGER_BLOB},
};

fn transform(input: &[u8], encrypt: bool) -> Result<Vec<u8>> {
    let source = CRYPT_INTEGER_BLOB { cbData: input.len().try_into()?, pbData: input.as_ptr().cast_mut() };
    let mut output = CRYPT_INTEGER_BLOB { cbData: 0, pbData: ptr::null_mut() };
    // SAFETY: `source` describes `input`, which outlives the call and is only read.
    let done = unsafe {
        if encrypt {
            CryptProtectData(&source, ptr::null(), ptr::null(), ptr::null(), ptr::null(), CRYPTPROTECT_UI_FORBIDDEN, &mut output)
        } else {
            CryptUnprotectData(&source, ptr::null_mut(), ptr::null(), ptr::null(), ptr::null(), CRYPTPROTECT_UI_FORBIDDEN, &mut output)
        }
    };
    if done == 0 {
        bail!("Windows could not {} the key", if encrypt { "encrypt" } else { "decrypt" });
    }
    // SAFETY: on success Windows hands back a buffer of this length, which we release.
    unsafe {
        let bytes = std::slice::from_raw_parts(output.pbData, output.cbData as usize).to_vec();
        LocalFree(output.pbData.cast());
        Ok(bytes)
    }
}

pub fn save(path: &Path, secret: &str) -> Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let draft = path.with_extension("tmp");
    fs::write(&draft, transform(secret.as_bytes(), true)?)?;
    fs::rename(draft, path).context("could not save the key")
}

/// Empty when nothing has been saved.
pub fn load(path: &Path) -> Result<String> {
    match fs::read(path) {
        Ok(bytes) => Ok(String::from_utf8(transform(&bytes, false)?)?),
        Err(error) if error.kind() == ErrorKind::NotFound => Ok(String::new()),
        Err(error) => Err(error).context("could not read the saved key"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_a_secret_encrypted() {
        let root = std::env::temp_dir().join(format!("volna-core-test-secret-{}", std::process::id()));
        let path = root.join("secret.dat");
        assert_eq!(load(&path).unwrap(), "");
        for secret in ["name=first", "name=second; other=value"] {
            save(&path, secret).unwrap();
            assert_eq!(load(&path).unwrap(), secret);
            let stored = fs::read(&path).unwrap();
            assert!(!stored.windows(5).any(|w| w == b"name="));
        }
        fs::write(&path, b"not encrypted").unwrap();
        assert!(load(&path).is_err());
        let _ = fs::remove_dir_all(root);
    }
}
