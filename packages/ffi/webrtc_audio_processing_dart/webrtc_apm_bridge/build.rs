fn main() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-cdylib-link-arg=-Wl,-headerpad_max_install_names");
        println!("cargo:rustc-cdylib-link-arg=-Wl,-install_name,@rpath/libbestie_webrtc_apm.dylib");
    }
}
