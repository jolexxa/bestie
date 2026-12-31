//! Thread ownership and bounded, interruptible transfer across the NeMo C ABI.
#[cfg(feature = "native")]
mod api;
#[cfg(feature = "native")]
mod sdk;
#[cfg(any(feature = "native", test))]
mod synthesis;
#[cfg(any(feature = "native", test))]
mod worker;

#[cfg(any(feature = "native", test))]
mod pcm {
    use crate::worker::Output;
    use std::ffi::c_void;

    pub const CHUNK: usize = 1024;

    /// The synthesizer owns the input bytes until this callback returns.
    pub unsafe extern "C" fn receive(
        bytes: *const u8,
        length: usize,
        userdata: *mut c_void,
    ) -> bool {
        if bytes.is_null() || userdata.is_null() || !length.is_multiple_of(2) {
            return false;
        }
        let output = &*userdata.cast::<Output<Vec<f32>>>();
        for chunk in std::slice::from_raw_parts(bytes, length).chunks(CHUNK * 2) {
            let samples = chunk
                .as_chunks::<2>()
                .0
                .iter()
                .map(|pair| i16::from_le_bytes(*pair) as f32 / 32768.)
                .collect();
            if !output.push(Ok(samples)) {
                return false;
            }
        }
        true
    }
}
