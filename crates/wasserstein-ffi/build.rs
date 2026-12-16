//! Build script: generates the C header (`include/wasserstein.h`) from the
//! crate's `#[no_mangle] extern "C"` surface with cbindgen.
//!
//! The generated header is committed; CI rebuilds the crate and fails on any
//! diff, so the header can never drift from the ABI.

use std::{env, fs, path::Path};

fn main() {
    println!("cargo:rerun-if-changed=src/lib.rs");
    println!("cargo:rerun-if-changed=cbindgen.toml");
    println!("cargo:rerun-if-changed=build.rs");

    let manifest_dir = env::var("CARGO_MANIFEST_DIR").unwrap_or_else(|_| ".".to_owned());
    let config_path = Path::new(&manifest_dir).join("cbindgen.toml");
    let config = match cbindgen::Config::from_file(&config_path) {
        Ok(config) => config,
        Err(error) => {
            println!(
                "cargo:warning=cbindgen config {}: {error}",
                config_path.display()
            );
            cbindgen::Config::default()
        }
    };

    let header = cbindgen::Builder::new()
        .with_crate(&manifest_dir)
        .with_config(config)
        .generate();

    match header {
        Ok(bindings) => {
            let mut rendered = Vec::new();
            bindings.write(&mut rendered);
            let header_path = Path::new(&manifest_dir)
                .join("include")
                .join("wasserstein.h");
            // Write only on change, keeping the file mtime stable.
            let unchanged = fs::read(&header_path).is_ok_and(|old| old == rendered);
            if !unchanged {
                let write =
                    fs::create_dir_all(header_path.parent().unwrap_or_else(|| Path::new(".")))
                        .and_then(|()| fs::write(&header_path, rendered));
                if let Err(error) = write {
                    println!(
                        "cargo:warning=could not write {}: {error}",
                        header_path.display()
                    );
                }
            }
        }
        Err(error) => println!("cargo:warning=cbindgen failed: {error}"),
    }
}
