//! Packs the built app, named by `VOLNA_BUNDLE`, into the launcher.

use std::{
    collections::hash_map::DefaultHasher,
    env, fs,
    hash::Hasher,
    path::PathBuf,
};

fn main() {
    // The same icon as the app inside.
    let icon = "../windows/runner/resources/app_icon.ico";
    println!("cargo:rerun-if-changed={icon}");
    winresource::WindowsResource::new()
        .set_icon(icon)
        .set("ProductName", "VolnaStream")
        .set("FileDescription", "VolnaStream")
        .compile()
        .expect("could not add the icon");

    println!("cargo:rerun-if-env-changed=VOLNA_BUNDLE");
    let bundle = PathBuf::from(env::var_os("VOLNA_BUNDLE").expect("set VOLNA_BUNDLE to the built app's folder"));
    println!("cargo:rerun-if-changed={}", bundle.display());
    assert!(bundle.join("volna_stream.exe").exists(), "{} holds no built app", bundle.display());

    let mut archive = tar::Builder::new(Vec::new());
    archive.append_dir_all("", &bundle).expect("could not pack the app");
    let archive = archive.into_inner().expect("could not pack the app");
    let packed = zstd::encode_all(archive.as_slice(), 19).expect("could not compress the app");

    // Names the folder the app is unpacked to, so a new build never runs old files.
    let mut hash = DefaultHasher::new();
    hash.write(&packed);
    println!("cargo:rustc-env=VOLNA_VERSION={:016x}", hash.finish());
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    fs::write(out.join("app.tar.zst"), packed).expect("could not write the packed app");
}
