//! Build script: compiles the C++ min-cost max-flow solver (`mcmf.cpp`)
//! into a static library linked by the `wasserstein` crate.

fn main() {
    cc::Build::new()
        .file("mcmf.cpp")
        .include(".")
        .opt_level(3)
        .cpp(true)
        .compile("libwasserstein.a");
    println!("cargo:rerun-if-changed=mcmf.cpp");
    println!("cargo:rerun-if-changed=lemon");
}
