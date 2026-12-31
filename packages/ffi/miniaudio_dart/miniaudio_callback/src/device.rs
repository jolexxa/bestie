//! All handles are confined to one client thread. Only the callback
//! borrows the queues concurrently, until ma_device_uninit returns.
#![allow(clippy::missing_safety_doc)]
use super::{
    audio::Levels,
    clip::Clip,
    endpoints::{Endpoint, Registration},
    mixer::{Mixer, Track, TrackInfo},
};
use std::ffi::{c_char, c_void, CStr, CString};
use std::mem::MaybeUninit;
use std::ptr::{null, null_mut};
use std::slice;
use std::sync::{atomic::Ordering, Arc};

#[allow(
    non_snake_case,
    non_camel_case_types,
    non_upper_case_globals,
    dead_code,
    clippy::all
)]
pub(super) mod ffi {
    include!(concat!(env!("OUT_DIR"), "/miniaudio.rs"));
}
use ffi::*;

pub struct Device {
    endpoint: Arc<Endpoint>,
    owner: Option<Owner>,
}

/// The callback borrows stable memory until the hardware has stopped.
struct Render {
    engine: *mut ma_engine,
    stream: Option<Arc<Endpoint>>,
}

impl Render {
    unsafe fn process(&self, mic: &[f32], out: &mut [f32]) {
        out.fill(0.);
        let mut rendered = 0;
        if ma_engine_read_pcm_frames(
            self.engine,
            out.as_mut_ptr().cast(),
            out.len() as u64,
            &mut rendered,
        ) != 0
        {
            out.fill(0.);
        }
        if let Some(stream) = &self.stream {
            stream
                .queues
                .mix(mic, out, stream.hands_free.load(Ordering::Acquire));
        } else {
            for sample in out {
                *sample = sample.clamp(-1., 1.);
            }
        }
    }
}

struct Hardware {
    device: Box<MaybeUninit<ma_device>>,
    render: Box<Render>,
    input_name: Option<CString>,
    output_name: Option<CString>,
}

impl Drop for Hardware {
    fn drop(&mut self) {
        unsafe { ma_device_uninit(self.device.as_mut_ptr()) };
    }
}

struct Owner {
    hardware: Option<Hardware>,
    registration: Option<Registration>,
    mixer: Mixer,
}

impl Device {
    fn suppressed(&self) -> bool {
        self.endpoint
            .queues
            .suppressed(self.endpoint.hands_free.load(Ordering::Acquire))
    }

    fn stop(&mut self) {
        if let Some(owner) = &mut self.owner {
            self.endpoint.revoke();
            owner.registration = None;
            owner.hardware = None;
        }
    }

    fn hardware(&self) -> Option<&Hardware> {
        self.owner.as_ref()?.hardware.as_ref()
    }

    fn control(&mut self, id: u64) -> Option<&mut Track> {
        self.owner.as_mut()?.mixer.control(id)
    }
}

fn snapshot_name(name: &[c_char]) -> Option<CString> {
    // C char has the same byte layout on both signed and unsigned targets.
    let bytes = unsafe { slice::from_raw_parts(name.as_ptr().cast(), name.len()) };
    let text = CStr::from_bytes_until_nul(bytes).ok()?;
    (!text.is_empty()).then(|| text.to_owned())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_create(muted: bool) -> *mut Device {
    let Some(mixer) = Mixer::new() else {
        return null_mut();
    };
    Box::into_raw(Box::new(Device {
        endpoint: Arc::new(Endpoint::new(muted)),
        owner: Some(Owner {
            mixer,
            registration: None,
            hardware: None,
        }),
    }))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_share(handle: *mut Device, hands_free: bool) -> u64 {
    let Some(state) = handle.as_mut() else {
        return 0;
    };
    let Some(owner) = state.owner.as_mut() else {
        return 0;
    };
    if owner.registration.is_some() {
        return 0;
    }
    state
        .endpoint
        .hands_free
        .store(hands_free, Ordering::Release);
    let registration = Registration::publish(state.endpoint.clone());
    let id = registration.0;
    owner.registration = Some(registration);
    id
}

#[no_mangle]
pub extern "C" fn bestie_ma_attach(token: u64) -> *mut Device {
    let Some(endpoint) = Registration::claim(token) else {
        return null_mut();
    };
    Box::into_raw(Box::new(Device {
        endpoint,
        owner: None,
    }))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_idle(handle: *mut Device) {
    if let Some(state) = handle.as_mut().filter(|s| s.owner.is_some()) {
        state.stop();
        state.endpoint = Arc::new(Endpoint::new(true));
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_suppressed(handle: *const Device) -> bool {
    handle.as_ref().is_some_and(Device::suppressed)
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_start(handle: *mut Device) -> i32 {
    start(handle, true)
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_output_only(handle: *mut Device) -> i32 {
    start(handle, false)
}

unsafe fn start(handle: *mut Device, duplex: bool) -> i32 {
    let Some(state) = handle.as_mut() else {
        return -1;
    };
    let Some(owner) = state.owner.as_mut() else {
        return -1;
    };
    if owner.hardware.is_some() {
        return -1;
    }
    let mut render = Box::new(Render {
        engine: owner.mixer.engine,
        stream: duplex.then(|| state.endpoint.clone()),
    });
    let mut device = Box::new_uninit();
    // Applies only to the device worker on backends that create one.
    // Native audio services schedule their own callbacks.
    let mut context = ma_context_config_init();
    context.threadPriority = ma_thread_priority_ma_thread_priority_realtime;
    let mut config = ma_device_config_init(if duplex {
        ma_device_type_ma_device_type_duplex
    } else {
        ma_device_type_ma_device_type_playback
    });
    config.sampleRate = 48000;
    config.periodSizeInFrames = super::PERIOD_FRAMES;
    config.playback.channels = 1;
    config.capture.channels = 1;
    config.capture.format = ma_format_ma_format_f32;
    config.playback.format = ma_format_ma_format_f32;
    config.pUserData = std::ptr::from_mut(&mut *render).cast();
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
    let latency = delay(
        capture.internalPeriodSizeInFrames,
        capture.internalPeriods,
        capture.internalSampleRate,
    ) + delay(
        playback.internalPeriodSizeInFrames,
        playback.internalPeriods,
        playback.internalSampleRate,
    );
    state.endpoint.delay.store(latency, Ordering::Release);
    let status = ma_device_start(device.as_mut_ptr());
    if status != 0 {
        ma_device_uninit(device.as_mut_ptr());
        return status;
    }
    owner.hardware = Some(Hardware {
        device,
        render,
        input_name,
        output_name,
    });
    0
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_input_name(handle: *const Device) -> *const c_char {
    handle
        .as_ref()
        .and_then(Device::hardware)
        .and_then(|hardware| hardware.input_name.as_ref())
        .map_or(null(), |name| name.as_ptr())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_output_name(handle: *const Device) -> *const c_char {
    handle
        .as_ref()
        .and_then(Device::hardware)
        .and_then(|hardware| hardware.output_name.as_ref())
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
    let state = &*((*device).pUserData as *const Render);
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
    let Some(owner) = &state.owner else {
        return false;
    };
    if owner.hardware.is_some() || input.is_null() || output.is_null() {
        return false;
    }
    let render = Render {
        engine: owner.mixer.engine,
        stream: Some(state.endpoint.clone()),
    };
    render.process(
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
    let Some(stream) = endpoint(handle) else {
        return false;
    };
    if mic.is_null() || reference.is_null() {
        return false;
    }
    stream.queues.read(
        slice::from_raw_parts_mut(mic, n as usize),
        slice::from_raw_parts_mut(reference, n as usize),
    )
}

unsafe fn endpoint<'a>(handle: *const Device) -> Option<&'a Endpoint> {
    let state = handle.as_ref()?;
    state.endpoint.active().then_some(state.endpoint.as_ref())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_write(handle: *const Device, data: *const f32, n: u32) -> u32 {
    let Some(stream) = endpoint(handle) else {
        return 0;
    };
    if data.is_null() {
        return 0;
    }
    stream.queues.write(slice::from_raw_parts(data, n as usize)) as u32
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_mute(handle: *const Device, muted: bool) {
    if let Some(stream) = endpoint(handle) {
        stream.queues.mute(muted);
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_flush(handle: *const Device) {
    if let Some(stream) = endpoint(handle) {
        stream.queues.flush();
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_discard_capture(handle: *const Device) {
    if let Some(stream) = endpoint(handle) {
        stream.queues.discard_capture();
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_status(handle: *const Device, levels: *mut Levels) -> bool {
    let Some(stream) = endpoint(handle) else {
        return false;
    };
    if levels.is_null() {
        return false;
    }
    levels.write(Levels {
        delay_ms: stream.delay.load(Ordering::Acquire),
        ..stream.queues.levels()
    });
    let Some(hardware) = (*handle).hardware() else {
        return true;
    };
    if hardware.render.stream.is_none() {
        (*levels).position = ma_engine_get_time_in_pcm_frames(hardware.render.engine);
    }
    ma_device_is_started(hardware.device.as_ptr()) != 0
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_close(handle: *mut Device) {
    if !handle.is_null() {
        let mut state = Box::from_raw(handle);
        state.stop();
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_clip(wav: *const u8, length: u32) -> *mut Clip {
    if wav.is_null() {
        return null_mut();
    }
    let Some(clip) = Clip::parse(slice::from_raw_parts(wav, length as usize)) else {
        return null_mut();
    };
    Box::into_raw(Box::new(clip))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_free_clip(clip: *mut Clip) {
    if !clip.is_null() {
        drop(Box::from_raw(clip));
    }
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_play(
    handle: *mut Device,
    clip: *const Clip,
    volume: f32,
    looping: bool,
) -> u64 {
    let Some(state) = handle.as_mut() else {
        return 0;
    };
    if state.suppressed() {
        return 0;
    }
    let (Some(owner), Some(clip)) = (&mut state.owner, clip.as_ref()) else {
        return 0;
    };
    owner.mixer.play(clip, volume, looping)
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_track(
    handle: *const Device,
    id: u64,
    info: *mut TrackInfo,
) -> bool {
    let Some(track) = handle
        .as_ref()
        .and_then(|d| d.owner.as_ref())
        .and_then(|owner| owner.mixer.track(id))
    else {
        return false;
    };
    if info.is_null() {
        return false;
    }
    info.write(track.info());
    true
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_pause(handle: *mut Device, id: u64) -> bool {
    handle
        .as_mut()
        .and_then(|d| d.control(id))
        .is_some_and(|track| track.pause())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_resume(handle: *mut Device, id: u64) -> bool {
    handle
        .as_mut()
        .and_then(|d| d.control(id))
        .is_some_and(|track| track.resume())
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_seek(handle: *mut Device, id: u64, position: u64) -> bool {
    handle
        .as_mut()
        .and_then(|d| d.control(id))
        .is_some_and(|track| track.seek(position))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_gain(
    handle: *mut Device,
    id: u64,
    volume: f32,
    frames: u64,
) -> bool {
    handle
        .as_mut()
        .and_then(|d| d.control(id))
        .is_some_and(|track| track.gain(volume, frames))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_stop(handle: *mut Device, id: u64, frames: u64) -> bool {
    handle
        .as_mut()
        .and_then(|d| d.control(id))
        .is_some_and(|track| track.stop(frames))
}

#[no_mangle]
pub unsafe extern "C" fn bestie_ma_retire(handle: *mut Device, id: u64) {
    if let Some(owner) = handle.as_mut().and_then(|d| d.owner.as_mut()) {
        owner.mixer.retire(id);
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
