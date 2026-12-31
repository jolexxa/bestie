use sonora::{AudioProcessing, Config, StreamConfig};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;

const MONO: StreamConfig = StreamConfig::new(48_000, 1);
const SAMPLES: usize = 480;

pub struct BestieApm {
    processor: AudioProcessing,
    scratch: [f32; SAMPLES],
}

impl BestieApm {
    fn new() -> Self {
        let config = Config {
            echo_canceller: Some(Default::default()),
            noise_suppression: None,
            ..Default::default()
        };
        Self {
            processor: AudioProcessing::builder()
                .capture_config(MONO)
                .render_config(MONO)
                .config(config)
                .build(),
            scratch: [0.0; SAMPLES],
        }
    }

    fn process(
        &mut self,
        render: &[f32; SAMPLES],
        capture: &mut [f32; SAMPLES],
        delay_ms: i32,
    ) -> Result<(), sonora::Error> {
        self.processor
            .process_render_f32(&[render], &mut [&mut self.scratch])?;
        self.processor.set_stream_delay_ms(delay_ms)?;
        self.processor
            .process_capture_f32(&[capture], &mut [&mut self.scratch])?;
        capture.copy_from_slice(&self.scratch);
        Ok(())
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn bestie_apm_create() -> *mut BestieApm {
    catch_unwind(|| Box::into_raw(Box::new(BestieApm::new()))).unwrap_or(ptr::null_mut())
}

/// # Safety
/// The caller has exclusive use of a live handle. The two disjoint planes
/// contain 480 floats each and capture is writable for the entire call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn bestie_apm_process(
    apm: *mut BestieApm,
    render: *const f32,
    capture: *mut f32,
    delay_ms: i32,
) -> i32 {
    if apm.is_null() || render.is_null() || capture.is_null() || delay_ms < 0 {
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| unsafe {
        (*apm).process(&*render.cast(), &mut *capture.cast(), delay_ms)
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(_)) => -2,
        Err(_) => -3,
    }
}

/// # Safety
/// The caller has exclusive use of a live handle.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn bestie_apm_reset(apm: *mut BestieApm) -> i32 {
    if apm.is_null() {
        return -1;
    }
    catch_unwind(AssertUnwindSafe(|| unsafe {
        (*apm).processor.initialize(MONO, MONO, MONO, MONO);
        0
    }))
    .unwrap_or(-3)
}

/// # Safety
/// The handle is null or live and must never be used after destruction.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn bestie_apm_destroy(apm: *mut BestieApm) {
    if !apm.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| unsafe { drop(Box::from_raw(apm)) }));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_invalid_frames_without_writing_capture() {
        let apm = bestie_apm_create();
        assert!(!apm.is_null());
        let mut capture = [0.5; SAMPLES];
        let render = [0.0; SAMPLES];
        unsafe {
            assert_ne!(
                bestie_apm_process(apm, ptr::null(), capture.as_mut_ptr(), 0),
                0
            );
            assert_ne!(
                bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), -1),
                0
            );
            assert_eq!(capture, [0.5; SAMPLES]);
            bestie_apm_destroy(apm);
            bestie_apm_destroy(ptr::null_mut());
        }
    }

    #[test]
    fn processes_silence_across_reset() {
        let apm = bestie_apm_create();
        assert!(!apm.is_null());
        let mut capture = [0.0; SAMPLES];
        let render = [0.0; SAMPLES];
        unsafe {
            assert_ne!(bestie_apm_reset(ptr::null_mut()), 0);
            for _ in 0..2 {
                assert_eq!(
                    bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), 40),
                    0
                );
                assert!(capture.iter().all(|v| v.abs() < 0.001));
                assert_eq!(bestie_apm_reset(apm), 0);
            }
            bestie_apm_destroy(apm);
        }
    }
}
