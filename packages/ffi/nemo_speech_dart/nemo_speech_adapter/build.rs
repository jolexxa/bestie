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
        .header(headers.join("tts.h").to_string_lossy())
        .allowlist_function("nemo_speech_(asr|tts)_.*")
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
    for lib in ["nemo_speech_asr_c", "nemo_speech_tts"] {
        println!("cargo:rustc-link-lib=dylib={lib}");
    }
    if cfg!(target_os = "macos") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-rpath,@loader_path");
        println!(
            "cargo:rustc-cdylib-link-arg=-Wl,-install_name,@rpath/libnemo_speech_adapter.dylib"
        );
    }
    if cfg!(target_os = "linux") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-rpath,$ORIGIN");
    }
}
