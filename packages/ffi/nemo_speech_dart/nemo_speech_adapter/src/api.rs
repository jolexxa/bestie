//! Client calls are serialized on the owning isolate. The adapter retains
//! all worker messages and copies each borrowed pointer before returning.
#![allow(clippy::missing_safety_doc)]
use crate::sdk::{Recognizer, Text};
use speech_worker::{Result, Worker};
use std::ffi::{c_char, CStr, CString};
use std::ptr::{null, null_mut};
use std::slice;

// Twelve seconds of 10 ms microphone blocks absorb short CPU spikes
// during builds. A stalled recognizer still has a bounded inbox.
const CAPTURE_BLOCKS: usize = 1200;

pub struct Adapter {
    capture: Worker<Vec<f32>, Text>,
    message: CString,
}

impl Adapter {
    fn start(asr: CString) -> Result<Self> {
        let (capture, _) = Worker::start("speech recognition", CAPTURE_BLOCKS, move || {
            Recognizer::load(asr)
        })?;
        Ok(Self {
            capture,
            message: CString::default(),
        })
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_open_recognizer(
    asr: *const c_char,
    error: *mut c_char,
    capacity: usize,
) -> *mut Adapter {
    let result = if asr.is_null() {
        Err(c"Missing recognition model path".to_owned())
    } else {
        Adapter::start(CStr::from_ptr(asr).to_owned())
    };
    match result {
        Ok(state) => Box::into_raw(Box::new(state)),
        Err(reason) => {
            if capacity > 0 && !error.is_null() {
                let message = reason.to_string_lossy();
                let length = message.floor_char_boundary(capacity - 1);
                std::ptr::copy_nonoverlapping(message.as_ptr().cast(), error, length);
                error.add(length).write(0);
            }
            null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_feed(
    state: *const Adapter,
    input: *const f32,
    count: usize,
) -> bool {
    if state.is_null() || count > 4800 || (count != 0 && input.is_null()) {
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
    if let Some(state) = state.as_ref() {
        state.capture.cancel();
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_next(state: *mut Adapter) -> i32 {
    let Some(state) = state.as_mut() else {
        return -1;
    };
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
    state
        .as_ref()
        .map_or(null(), |state| state.message.as_ptr())
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_close(state: *mut Adapter) {
    if !state.is_null() {
        drop(Box::from_raw(state));
    }
}

#[no_mangle]
pub unsafe extern "C" fn nemo_adapter_pending(state: *const Adapter) -> usize {
    state.as_ref().map_or(0, |state| state.capture.pending())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_paths_return_terminated_errors() {
        let paths = [
            null(),
            c"".as_ptr(),
            c".".as_ptr(),
            c"\xff".as_ptr(),
            c"missing/model.gguf".as_ptr(),
        ];
        for path in paths {
            let mut message = [1; 8];
            unsafe {
                assert!(nemo_adapter_open_recognizer(path, message.as_mut_ptr(), 7).is_null());
                assert_ne!(message[0], 0);
                assert_eq!(message[6], 0);
                assert_eq!(message[7], 1);
            }
        }
    }

    #[test]
    fn failures_allow_empty_error_buffers_and_null_handles() {
        unsafe {
            let mut untouched = 10;
            assert!(nemo_adapter_open_recognizer(null(), &mut untouched, 0).is_null());
            assert_eq!(untouched, 10);
            assert!(nemo_adapter_open_recognizer(null(), null_mut(), 1).is_null());
            assert!(!nemo_adapter_feed(null(), null(), 0));
            nemo_adapter_reset(null());
            assert_eq!(nemo_adapter_pending(null()), 0);
            assert_eq!(nemo_adapter_next(null_mut()), -1);
            assert!(nemo_adapter_message(null()).is_null());
            nemo_adapter_close(null_mut());
        }
    }
}
