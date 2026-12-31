#[cfg(not(feature = "native"))]
fn main() {}

#[cfg(feature = "native")]
fn main() {
    use std::{env, path::PathBuf};
    println!("cargo:rerun-if-env-changed=MINIAUDIO_HEADER");
    let header = env::var("MINIAUDIO_HEADER").expect("run dart tool/build_speech_assets.dart");
    println!("cargo:rerun-if-changed={header}");
    bindgen::Builder::default()
        .header(header)
        .clang_args([
            "-DMA_NO_ENGINE",
            "-DMA_NO_RESOURCE_MANAGER",
            "-DMA_NO_NODE_GRAPH",
            "-DMA_NO_ENCODING",
            "-DMA_NO_DECODING",
            "-DMA_NO_NULL",
        ])
        .allowlist_function("ma_context_config_init")
        .allowlist_function("ma_device_(config_init|init_ex|start|is_started|uninit)")
        .allowlist_function("ma_resampler_(config_init|init|process_pcm_frames|uninit)")
        .generate_comments(false)
        .derive_debug(false)
        .layout_tests(false)
        .generate()
        .expect("invalid miniaudio header")
        .write_to_file(PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("miniaudio.rs"))
        .unwrap();
}
