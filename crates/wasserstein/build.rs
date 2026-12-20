//! Build script: compiles the C++ min-cost max-flow solver (`mcmf.cpp`)
//! into a static library linked by the `wasserstein` crate.

use std::path::{Path, PathBuf};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut cfg = cc::Build::new();
    // The solver sources need C++11 (`<cstdint>` with the `std::` names);
    // older default standards (e.g. gcc 5's gnu++98) reject them. c++14 is
    // the lowest standard every supported compiler family accepts (MSVC has
    // no c++11).
    cfg.file("mcmf.cpp")
        .include(".")
        .opt_level(3)
        .cpp(true)
        .std("c++14");

    if std::env::var("TARGET").unwrap_or_default() == "wasm32-unknown-unknown" {
        configure_wasm(&mut cfg)?;
    }

    cfg.compile("libwasserstein.a");
    println!("cargo:rerun-if-changed=mcmf.cpp");
    println!("cargo:rerun-if-changed=lemon");
    Ok(())
}

/// clang ships no C++ headers or runtime for `wasm32-unknown-unknown`, so
/// point the build at the compiler's C++ sysroot (wasi-sdk), fill the
/// freestanding gaps, and link the C++ runtime archives. The C symbols the
/// archives reference but rustc does not provide are shimmed by the
/// `wasserstein-wasm` crate.
fn configure_wasm(cfg: &mut cc::Build) -> Result<(), Box<dyn std::error::Error>> {
    let sysroot = wasm_sysroot()?;

    // wasi-libc guards `wasi/version.h` behind a WASI target check that
    // rustc's triple fails; the shim defines what the headers consume.
    let shim = PathBuf::from(std::env::var("OUT_DIR")?).join("wasm-shim");
    std::fs::create_dir_all(shim.join("wasi"))?;
    std::fs::write(shim.join("wasi").join("version.h"), WASI_VERSION_H)?;
    cfg.flag("-isystem").flag(shim);

    // libc++ picks its rune table from the platform macros; the default
    // table is the portable choice. `-DNDEBUG` drops the asserts, whose
    // `__assert_fail` no archive here provides.
    cfg.flag("-D_LIBCPP_PROVIDES_DEFAULT_RUNE_TABLE");
    cfg.flag("-DNDEBUG");

    // cc's default C++ stdlib resolves to `stdc++` on this target (its
    // libc++ detection is disabled for wasm32), which the sysroot does not
    // ship. Link the wasi-sdk archives below instead.
    cfg.cpp_link_stdlib(None::<&str>);

    println!(
        "cargo:rustc-link-search=native={}",
        sysroot
            .join("lib")
            .join("wasm32-wasip1")
            .join("eh")
            .display()
    );
    println!("cargo:rustc-link-lib=static=c++abi");
    println!("cargo:rustc-link-lib=static=c++");
    println!("cargo:rustc-link-lib=static=unwind");
    Ok(())
}

/// The wasi-sdk sysroot: `WASI_SDK_PATH` when set, else derived from the
/// C++ compiler `cc` resolves for this target (wasi-sdk's layout places the
/// sysroot two levels above its `bin`).
fn wasm_sysroot() -> Result<PathBuf, Box<dyn std::error::Error>> {
    if let Ok(sdk) = std::env::var("WASI_SDK_PATH") {
        return Ok(Path::new(&sdk).join("share").join("wasi-sysroot"));
    }
    let cxx = std::env::var("CXX_wasm32_unknown_unknown")
        .or_else(|_| std::env::var("CXX_wasm32-unknown-unknown"))
        .or_else(|_| std::env::var("CXX"))
        .unwrap_or_else(|_| "clang++".into());
    let derived = Path::new(&cxx)
        .parent()
        .map(|bin| bin.join("..").join("share").join("wasi-sysroot"));
    match derived {
        Some(sysroot) if sysroot.is_dir() => Ok(sysroot),
        _ => Err(format!(
            "no C++ sysroot for wasm32-unknown-unknown via {cxx}; \
             install wasi-sdk or set WASI_SDK_PATH"
        )
        .into()),
    }
}

const WASI_VERSION_H: &str = "\
#ifndef __WASI_VERSION_H
#define __WASI_VERSION_H
#define __wasip1__
#define __wasi_sdk_major__ 35
#define __wasi_sdk_version__ \"35.0+m\"
#endif
";
