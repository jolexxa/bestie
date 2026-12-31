//! Bounded CPU speech synthesis. Every handle has a single owner. All UTF-8
//! inputs are borrowed for the duration of one call and copied before queuing.
mod synthesis;
mod tempo;

use speech_worker::{Result, Worker};
use std::ffi::{CStr, CString, c_char};
use std::path::PathBuf;
use std::ptr;
use synthesis::{Audio, CHUNK, Synthesizer, Utterance};

pub struct Adapter {
    worker: Worker<Utterance, Audio>,
    rate: i32,
    message: CString,
}

unsafe fn string(input: *const c_char) -> Result<String> {
    if !input.is_null()
        && let Ok(value) = unsafe { CStr::from_ptr(input) }.to_str()
        && !value.is_empty()
    {
        return Ok(value.to_owned());
    }
    Err(c"Expected nonempty UTF-8".to_owned())
}

impl Adapter {
    fn start(model: PathBuf, voice: PathBuf) -> Result<Self> {
        let (worker, rate) = Worker::start("speech synthesis", 4, move || {
            Synthesizer::load(model, voice)
        })?;
        Ok(Self {
            worker,
            rate,
            message: CString::default(),
        })
    }
}

unsafe fn write_error(error: *mut c_char, capacity: usize, message: &CStr) {
    if error.is_null() || capacity == 0 {
        return;
    }
    let bytes = message.to_bytes();
    let mut count = bytes.len().min(capacity - 1);
    while count > 0 && count < bytes.len() && bytes[count] & 0xc0 == 0x80 {
        count -= 1;
    }
    unsafe {
        ptr::copy_nonoverlapping(message.as_ptr(), error, count);
        error.add(count).write(0);
    }
}

/// # Safety
/// The paths must be terminated strings and the optional error buffer writable
/// for capacity bytes. Close a successful handle once on the owning isolate.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_open(
    model: *const c_char,
    voice: *const c_char,
    error: *mut c_char,
    capacity: usize,
) -> *mut Adapter {
    let open = || {
        let model = unsafe { string(model) }?;
        let voice = unsafe { string(voice) }?;
        Adapter::start(model.into(), voice.into())
    };
    match open() {
        Ok(adapter) => Box::into_raw(Box::new(adapter)),
        Err(message) => {
            unsafe { write_error(error, capacity, &message) };
            ptr::null_mut()
        }
    }
}

/// # Safety
/// State is null or a live handle with no concurrent calls.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_rate(state: *const Adapter) -> i32 {
    unsafe { state.as_ref() }.map_or(0, |adapter| adapter.rate)
}

/// # Safety
/// State is a live handle. Text and voice must be terminated strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_speak_at_speed(
    state: *const Adapter,
    text: *const c_char,
    voice: *const c_char,
    speed: f32,
) -> bool {
    if !(0.75..=2.5).contains(&speed) {
        return false;
    }
    let Some(adapter) = (unsafe { state.as_ref() }) else {
        return false;
    };
    let Ok(text) = (unsafe { string(text) }) else {
        return false;
    };
    let Ok(voice) = (unsafe { string(voice) }) else {
        return false;
    };
    adapter.worker.submit(Utterance {
        text,
        voice: voice.into(),
        speed,
    })
}

/// # Safety
/// State is null or a live handle with no concurrent calls.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_cancel(state: *const Adapter) {
    if let Some(adapter) = unsafe { state.as_ref() } {
        adapter.worker.cancel();
    }
}

/// # Safety
/// The caller owns the handle exclusively. The output must be disjoint
/// from it and writable for capacity float samples.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_read(
    state: *mut Adapter,
    output: *mut f32,
    capacity: usize,
) -> i32 {
    let Some(adapter) = (unsafe { state.as_mut() }) else {
        return -2;
    };
    if output.is_null() || capacity < CHUNK {
        adapter.message = c"Invalid output buffer".to_owned();
        return -2;
    }
    match adapter.worker.next() {
        None => 0,
        Some(Ok(Audio::Finished)) => -1,
        Some(Ok(Audio::Samples(samples))) => {
            unsafe { ptr::copy_nonoverlapping(samples.as_ptr(), output, samples.len()) };
            samples.len() as i32
        }
        Some(Err(message)) => {
            adapter.message = message;
            -2
        }
    }
}

/// # Safety
/// State is a live handle. Copy the returned bytes before reading or closing.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_message(state: *const Adapter) -> *const c_char {
    unsafe { state.as_ref() }.map_or(c"Invalid synthesizer".as_ptr(), |s| s.message.as_ptr())
}

/// # Safety
/// State must be null or a live handle. No subsequent calls may use it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ptts_adapter_close(state: *mut Adapter) {
    if !state.is_null() {
        drop(unsafe { Box::from_raw(state) });
    }
}

#[cfg(test)]
mod tests;
