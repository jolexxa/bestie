//! Client calls are serialized on the owning isolate. The adapter retains
//! all worker messages and copies each borrowed pointer before returning.
#![allow(clippy::missing_safety_doc)]
use crate::sdk::{Recognizer, Synthesizer, Text};
use crate::worker::{Result, Worker};
use std::ffi::{c_char, CStr, CString};
use std::slice;

pub struct Adapter {
    capture: Worker<Vec<f32>, Text>,
    playback: Worker<CString, Vec<f32>>,
    rate: i32,
    message: CString,
}

impl Adapter {
    fn start(
        asr: CString,
        tts: CString,
        codec: CString,
        tokenizer: CString,
        seed: i32,
    ) -> Result<Self> {
        let (capture, _) = Worker::start("speech recognition", 300, move || Recognizer::load(asr))?;
        let (playback, rate) = Worker::start("speech synthesis", 4, move || {
            Synthesizer::load(tts, codec, tokenizer, seed)
        })?;
        Ok(Self {
            capture,
            playback,
            rate,
            message: CString::default(),
        })
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_open(
    asr: *const c_char,
    tts: *const c_char,
    codec: *const c_char,
    tokenizer: *const c_char,
    error: *mut c_char,
    size: usize,
    seed: i32,
) -> *mut Adapter {
    if [asr, tts, codec, tokenizer].iter().any(|ptr| ptr.is_null()) {
        return std::ptr::null_mut();
    }
    let [asr, tts, codec, tokenizer] =
        [asr, tts, codec, tokenizer].map(|path| CStr::from_ptr(path).to_owned());
    match Adapter::start(asr, tts, codec, tokenizer, seed) {
        Ok(state) => Box::into_raw(Box::new(state)),
        Err(reason) => {
            if size > 0 && !error.is_null() {
                let n = reason.as_bytes().len().min(size - 1);
                std::ptr::copy_nonoverlapping(reason.as_ptr(), error, n);
                error.add(n).write(0);
            }
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_rate(state: *const Adapter) -> i32 {
    (*state).rate
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_feed(
    state: *const Adapter,
    input: *const f32,
    count: usize,
) -> bool {
    if count > 4800 || (count != 0 && input.is_null()) {
        return false;
    }
    let data = if count == 0 {
        Vec::new()
    } else {
        slice::from_raw_parts(input, count).to_vec()
    };
    (*state).capture.submit(data)
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_reset(state: *const Adapter) {
    (*state).capture.cancel()
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_next(state: *mut Adapter) -> i32 {
    let state = &mut *state;
    match state.capture.next() {
        None => 0,
        Some(Ok(text)) => {
            state.message = text.content;
            if text.complete {
                2
            } else {
                1
            }
        }
        Some(Err(message)) => {
            state.message = message;
            -1
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_message(state: *const Adapter) -> *const c_char {
    (*state).message.as_ptr()
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_speak(state: *const Adapter, text: *const c_char) -> bool {
    !text.is_null() && (*state).playback.submit(CStr::from_ptr(text).to_owned())
}
#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_cancel(state: *const Adapter) {
    (*state).playback.cancel()
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_read(
    state: *mut Adapter,
    output: *mut f32,
    capacity: usize,
) -> i32 {
    let state = &mut *state;
    if output.is_null() || capacity < crate::pcm::CHUNK {
        return -2;
    }
    match state.playback.next() {
        None => 0,
        Some(Ok(samples)) if samples.is_empty() => -1,
        Some(Ok(samples)) => {
            std::ptr::copy_nonoverlapping(samples.as_ptr(), output, samples.len());
            samples.len() as i32
        }
        Some(Err(message)) => {
            state.message = message;
            -2
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_close(state: *mut Adapter) {
    if !state.is_null() {
        let adapter = Box::from_raw(state);
        adapter.playback.cancel();
        adapter.capture.cancel();
        drop(adapter);
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_pending(state: *const Adapter) -> usize {
    (*state).capture.pending()
}
