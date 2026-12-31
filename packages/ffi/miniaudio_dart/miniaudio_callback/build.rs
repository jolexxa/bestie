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
            "-DMA_NO_RESOURCE_MANAGER",
            "-DMA_NO_ENCODING",
            "-DMA_NO_DECODING",
            "-DMA_NO_NULL",
        ])
        .allowlist_function("ma_context_config_init")
        .allowlist_function("ma_device_(config_init|init_ex|start|is_started|uninit)")
        .allowlist_function("ma_resampler_(config_init|init|process_pcm_frames|uninit)")
        .allowlist_function("ma_engine_(config_init|init|uninit|read_pcm_frames|get_time_in_pcm_frames)")
        .allowlist_function("ma_audio_buffer_ref_(init|uninit)")
        .allowlist_function("ma_sound_(init_from_data_source|uninit|start|stop|at_end|is_playing|get_time_in_pcm_frames|seek_to_pcm_frame|set_fade_in_pcm_frames|stop_with_fade_in_pcm_frames)")
        .allowlist_type("ma_sound_flags")
        .generate_comments(false)
        .derive_debug(false)
        .layout_tests(false)
        .generate()
        .expect("invalid miniaudio header")
        .write_to_file(PathBuf::from(env::var_os("OUT_DIR").unwrap()).join("miniaudio.rs"))
        .unwrap();
}
