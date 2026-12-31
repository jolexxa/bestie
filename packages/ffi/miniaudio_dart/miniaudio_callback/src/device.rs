//! All handles are confined to one client thread. Only the callback
//! borrows the queues concurrently, until ma_device_uninit returns.
#![allow(clippy::missing_safety_doc)]
use super::audio::{Duplex, Levels};
use std::ffi::{c_char, c_void, CStr, CString};
use std::mem::MaybeUninit;
use std::ptr::{null, null_mut};
use std::slice;

#[allow(
    non_snake_case,
    non_camel_case_types,
    non_upper_case_globals,
    dead_code,
    clippy::all
)]
mod ffi {
    include!(concat!(env!("OUT_DIR"), "/miniaudio.rs"));
}
use ffi::*;

pub struct Device {
    queues: Box<Duplex>,
    device: Option<Box<MaybeUninit<ma_device>>>,
    input_name: Option<CString>,
    output_name: Option<CString>,
    delay: u32,
}

fn snapshot_name(name: &[c_char]) -> Option<CString> {
    // C char has the same byte layout on both signed and unsigned targets.
    let bytes = unsafe { slice::from_raw_parts(name.as_ptr().cast(), name.len()) };
    let text = CStr::from_bytes_until_nul(bytes).ok()?;
    (!text.is_empty()).then(|| text.to_owned())
}

#[no_mangle]
pub extern "C" fn bestie_ma_create(muted: bool) -> *mut Device {
    Box::into_raw(Box::new(Device {
        queues: Box::new(Duplex::new(muted)),
        device: None,
        input_name: None,
        output_name: None,
        delay: 0,
    }))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_start(handle: *mut Device) -> i32 {
    let Some(state) = handle.as_mut() else {
        return -1;
    };
    if state.device.is_some() {
        return -1;
    }
    let mut device = Box::new_uninit();
    // Applies only to the device worker on backends that create one.
    // Native audio services schedule their own callbacks.
    let mut context = ma_context_config_init();
    context.threadPriority = ma_thread_priority_ma_thread_priority_realtime;
    let mut config = ma_device_config_init(ma_device_type_ma_device_type_duplex);
    config.sampleRate = 48000;
    config.periodSizeInFrames = 480;
    config.playback.channels = 1;
    config.capture.channels = 1;
    config.capture.format = ma_format_ma_format_f32;
    config.playback.format = ma_format_ma_format_f32;
    config.pUserData = std::ptr::from_ref(&*state.queues).cast_mut().cast();
    config.dataCallback = Some(bestie_ma_data_callback);
    let status = ma_device_init_ex(null(), 0, &context, &config, device.as_mut_ptr());
    if status != 0 {
        return status;
    }
    let delay = |frames: u32, periods: u32, rate: u32| {
        (1_000 * frames as u64 * periods.max(1) as u64 / rate.max(1) as u64) as u32
    };
    let stream = device.as_ptr();
    let capture = &(*stream).capture;
    let playback = &(*stream).playback;
    // Initialization has already resolved both endpoints. Copy their names
    // before callbacks start so a later route change cannot mutate them.
    let input_name = snapshot_name(&capture.name);
    let output_name = snapshot_name(&playback.name);
    state.delay = delay(
        capture.internalPeriodSizeInFrames,
        capture.internalPeriods,
        capture.internalSampleRate,
    ) + delay(
        playback.internalPeriodSizeInFrames,
        playback.internalPeriods,
        playback.internalSampleRate,
    );
    let status = ma_device_start(device.as_mut_ptr());
    if status != 0 {
        ma_device_uninit(device.as_mut_ptr());
        return status;
    }
    state.device = Some(device);
    state.input_name = input_name;
    state.output_name = output_name;
    0
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_input_name(handle: *const Device) -> *const c_char {
    handle
        .as_ref()
        .and_then(|state| state.input_name.as_ref())
        .map_or(null(), |name| name.as_ptr())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_output_name(handle: *const Device) -> *const c_char {
    handle
        .as_ref()
        .and_then(|state| state.output_name.as_ref())
        .map_or(null(), |name| name.as_ptr())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_data_callback(
    device: *mut ma_device,
    output: *mut c_void,
    input: *const c_void,
    frames: u32,
) {
    if frames == 0 || output.is_null() {
        return;
    }
    let state = &*((*device).pUserData as *const Duplex);
    let mic = if input.is_null() {
        &[]
    } else {
        slice::from_raw_parts(input.cast(), frames as usize)
    };
    state.process(
        mic,
        slice::from_raw_parts_mut(output.cast(), frames as usize),
    );
}

// Offline duplex fixtures exercise the identical transfer path.
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_process(
    handle: *const Device,
    input: *const f32,
    output: *mut f32,
    n: u32,
) -> bool {
    let Some(state) = handle.as_ref() else {
        return false;
    };
    if state.device.is_some() || input.is_null() || output.is_null() {
        return false;
    }
    state.queues.process(
        slice::from_raw_parts(input, n as usize),
        slice::from_raw_parts_mut(output, n as usize),
    );
    true
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_read(
    handle: *const Device,
    mic: *mut f32,
    reference: *mut f32,
    n: u32,
) -> bool {
    if handle.is_null() || mic.is_null() || reference.is_null() {
        return false;
    }
    (*handle).queues.read(
        slice::from_raw_parts_mut(mic, n as usize),
        slice::from_raw_parts_mut(reference, n as usize),
    )
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_write(handle: *const Device, data: *const f32, n: u32) -> u32 {
    if handle.is_null() || data.is_null() {
        return 0;
    }
    (*handle)
        .queues
        .write(slice::from_raw_parts(data, n as usize)) as u32
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_mute(handle: *const Device, muted: bool) {
    if let Some(state) = handle.as_ref() {
        state.queues.mute(muted)
    }
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_flush(handle: *const Device) {
    if let Some(state) = handle.as_ref() {
        state.queues.flush()
    }
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_discard_capture(handle: *const Device) {
    if let Some(state) = handle.as_ref() {
        state.queues.discard_capture()
    }
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_status(handle: *const Device, levels: *mut Levels) -> bool {
    let Some(state) = handle.as_ref() else {
        return false;
    };
    if levels.is_null() {
        return false;
    }
    levels.write(Levels {
        delay_ms: state.delay,
        ..state.queues.levels()
    });
    state
        .device
        .as_ref()
        .is_none_or(|device| ma_device_is_started(device.as_ptr()) != 0)
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_close(handle: *mut Device) {
    if !handle.is_null() {
        let mut state = Box::from_raw(handle);
        if let Some(mut device) = state.device.take() {
            ma_device_uninit(device.as_mut_ptr())
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_resampler(rate: u32) -> *mut ma_resampler {
    let config = ma_resampler_config_init(
        ma_format_ma_format_f32,
        1,
        rate,
        48000,
        ma_resample_algorithm_ma_resample_algorithm_linear,
    );
    let mut converter = Box::new_uninit();
    if ma_resampler_init(&config, null(), converter.as_mut_ptr()) != 0 {
        return null_mut();
    }
    Box::into_raw(converter).cast()
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_convert(
    handle: *mut ma_resampler,
    input: *const f32,
    n: u32,
    output: *mut f32,
    capacity: u32,
) -> i32 {
    if handle.is_null() || input.is_null() || output.is_null() {
        return -1;
    }
    let mut src = n as u64;
    let mut dest = capacity as u64;
    let status =
        ma_resampler_process_pcm_frames(handle, input.cast(), &mut src, output.cast(), &mut dest);
    if status != 0 || src != n as u64 {
        return -1;
    }
    dest as i32
}
#[no_mangle]
pub unsafe extern "C" fn bestie_ma_free_resampler(handle: *mut ma_resampler) {
    if !handle.is_null() {
        ma_resampler_uninit(handle, null());
        drop(Box::from_raw(handle.cast::<MaybeUninit<ma_resampler>>()));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn endpoint_labels_are_bounded_and_owned() {
        assert!(snapshot_name(&[0; 256]).is_none());
        assert!(snapshot_name(&[1; 256]).is_none());
        let mut label = [1, 0, 2];
        let snapshot = snapshot_name(&label).unwrap();
        label.fill(0);
        assert_eq!(snapshot.as_bytes(), &[1]);
    }

    #[test]
    fn offline_queues_have_no_endpoints() {
        let handle = bestie_ma_create(true);
        unsafe {
            assert!(bestie_ma_input_name(null()).is_null());
            assert!(bestie_ma_output_name(null()).is_null());
            assert!(bestie_ma_input_name(handle).is_null());
            assert!(bestie_ma_output_name(handle).is_null());
            drop(Box::from_raw(handle));
        }
    }
}
