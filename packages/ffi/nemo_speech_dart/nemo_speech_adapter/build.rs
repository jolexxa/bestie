#[cfg(not(feature = "native"))]
fn main() {}

#[cfg(feature = "native")]
fn main() {
    use std::{env, path::PathBuf};
    println!("cargo:rerun-if-env-changed=NEMO_SDK");
    let sdk =
        PathBuf::from(env::var_os("NEMO_SDK").expect("run dart tool/build_speech_assets.dart"));
    let headers = sdk.join("include/nemo_speech");
    println!("cargo:rerun-if-changed={}", headers.display());
    bindgen::Builder::default()
        .header(headers.join("asr.h").to_string_lossy())
        .allowlist_function("nemo_speech_asr_.*")
        .generate_comments(false)
        .derive_default(true)
        .derive_debug(false)
        .layout_tests(false)
        .generate()
        .expect("invalid NeMo headers")
        .write_to_file(PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("nemo.rs"))
        .unwrap();
    println!(
        "cargo:rustc-link-search=native={}",
        sdk.join("lib").display()
    );
    println!("cargo:rustc-link-lib=dylib=nemo_speech_asr_c");
    match env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            println!("cargo:rustc-cdylib-link-arg=-Wl,-rpath,@loader_path");
            println!(
                "cargo:rustc-cdylib-link-arg=-Wl,-install_name,@rpath/libnemo_speech_adapter.dylib"
            );
        }
        Ok("linux") => println!("cargo:rustc-cdylib-link-arg=-Wl,-rpath,$ORIGIN"),
        _ => {}
    }
}
