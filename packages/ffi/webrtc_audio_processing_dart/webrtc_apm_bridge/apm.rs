use sonora::config::{EchoCanceller, EchoCanceller3Config, TransparentModeType};
use sonora::{AudioProcessing, Config, StreamConfig};
use sonora_agc2::vad_wrapper::VoiceActivityDetectorWrapper;
use sonora_simd::detect_backend;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;

const MONO: StreamConfig = StreamConfig::new(48_000, 1);
const SAMPLES: usize = 480;

pub struct BestieApm {
    processor: AudioProcessing,
    detector: VoiceActivityDetectorWrapper,
    voice_probability: f32,
    scratch: [f32; SAMPLES],
}

fn new_detector() -> VoiceActivityDetectorWrapper {
    VoiceActivityDetectorWrapper::new(detect_backend(), MONO.sample_rate_hz() as i32)
}

impl BestieApm {
    fn new() -> Self {
        let config = Config {
            // Let a quiet talker through promptly when the microphone picks
            // up no speaker echo, as with a headset.
            echo_canceller: Some(EchoCanceller {
                transparent_mode: TransparentModeType::Hmm,
                ..Default::default()
            }),
            noise_suppression: None,
            ..Default::default()
        };
        // After full suppression the gain limit doubles every 4 ms. Let it
        // recover in time to pass short syllables during an interruption.
        let mut aec = EchoCanceller3Config::default();
        aec.suppressor.floor_first_increase = 0.005;
        Self {
            processor: AudioProcessing::builder()
                .capture_config(MONO)
                .render_config(MONO)
                .config(config)
                .echo_canceller3_config(aec)
                .build(),
            detector: new_detector(),
            voice_probability: 0.0,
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
        // The detector expects FloatS16. The capture plane stays normalized.
        let scaled = self.scratch.map(|sample| sample.clamp(-1.0, 1.0) * 32768.0);
        let probability = self.detector.analyze(&scaled);
        if probability.is_finite() {
            self.voice_probability = probability.clamp(0.0, 1.0);
        }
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
    let Some(apm) = (unsafe { apm.as_mut() }) else {
        return -1;
    };
    apm.voice_probability = 0.0;
    if render.is_null() || capture.is_null() || delay_ms < 0 {
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| unsafe {
        apm.process(&*render.cast(), &mut *capture.cast(), delay_ms)
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(_)) => -2,
        Err(_) => -3,
    }
}

/// # Safety
/// The handle is null or live and not being modified.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn bestie_apm_voice_probability(apm: *const BestieApm) -> f32 {
    unsafe { apm.as_ref() }.map_or(0.0, |apm| apm.voice_probability)
}

/// # Safety
/// The caller has exclusive use of a live handle.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn bestie_apm_reset(apm: *mut BestieApm) -> i32 {
    let Some(apm) = (unsafe { apm.as_mut() }) else {
        return -1;
    };
    apm.voice_probability = 0.0;
    catch_unwind(AssertUnwindSafe(|| {
        apm.processor.initialize(MONO, MONO, MONO, MONO);
        apm.detector = new_detector();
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
            assert_eq!(bestie_apm_voice_probability(ptr::null()), 0.0);
            assert_eq!(bestie_apm_voice_probability(apm), 0.0);
            for _ in 0..2 {
                assert_eq!(
                    bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), 40),
                    0
                );
                assert!(capture.iter().all(|v| v.abs() < 0.001));
                assert_eq!(bestie_apm_voice_probability(apm), 0.0);
                assert_eq!(bestie_apm_reset(apm), 0);
            }
            bestie_apm_destroy(apm);
        }
    }

    #[test]
    fn keeps_the_start_of_quiet_speech_when_there_is_no_acoustic_return() {
        const INTERRUPTION: usize = 350;
        const FIRST_200_MS: usize = 20;
        let mut apm = BestieApm::new();
        let mut render = [0.0; SAMPLES];
        let mut capture = [0.0; SAMPLES];
        let mut received = 0.;
        let mut sent = 0.;
        let turn = std::f32::consts::TAU / 48_000.0;
        // The headset microphone picks up only a faint hum before the user
        // interrupts a long reply at a lower level than the headphones.
        for frame in 0..INTERRUPTION + FIRST_200_MS {
            for i in 0..SAMPLES {
                let t = turn * (frame * SAMPLES + i) as f32;
                render[i] = 0.12 * (231. * t).sin() + 0.06 * (933. * t).sin();
                capture[i] = 0.0002 * (60. * t).sin();
                if frame >= INTERRUPTION {
                    capture[i] += 0.006 * (151. * t).sin() + 0.003 * (604. * t).sin();
                    sent += capture[i] * capture[i];
                }
            }
            apm.process(&render, &mut capture, 30).unwrap();
            if frame >= INTERRUPTION {
                received += capture.iter().map(|x| x * x).sum::<f32>();
            }
        }
        assert!(received > sent * 0.2, "received {received} of {sent}");
    }

    #[test]
    fn keeps_a_short_syllable_over_a_changing_speaker_echo() {
        const START: usize = 200;
        const VOICED: usize = 4;
        const TAIL: usize = 2;
        // A rising pitch returns through a 40 ms path and two later reflections.
        let phase = std::f64::consts::TAU / 48_000.;
        let speaker = |sample: usize| {
            let seconds = sample as f64 / 48_000.;
            let pitch = phase * sample as f64 * (168. + 40. * seconds);
            0.14 * (pitch.sin() + 0.4 * (6. * pitch).sin())
        };
        let mut apm = BestieApm::new();
        let mut render = [0.; SAMPLES];
        let mut capture = [0.; SAMPLES];
        let mut sent = 0.;
        let mut received = 0.;
        for frame in 0..START + VOICED + TAIL {
            for i in 0..SAMPLES {
                let sample = frame * SAMPLES + i;
                render[i] = speaker(sample) as f32;
                let mut mic = 0.;
                if sample >= 4512 {
                    mic = 0.21 * speaker(sample - 1920) + 0.075 * speaker(sample - 3216)
                        - 0.03 * speaker(sample - 4512);
                }
                if (START..START + VOICED).contains(&frame) {
                    let t = phase * sample as f64;
                    let voice = 0.1 * ((183. * t).sin() + 0.5 * (732. * t).sin());
                    sent += voice * voice;
                    mic += voice;
                }
                capture[i] = mic as f32;
            }
            apm.process(&render, &mut capture, 40).unwrap();
            if frame >= START {
                received += capture.iter().map(|&x| f64::from(x).powi(2)).sum::<f64>();
            }
        }
        assert!(received > sent * 0.2, "received {received} of {sent}");
    }

    #[test]
    fn scores_voiced_frames_without_rescaling_capture_and_clears_stale_scores() {
        let apm = bestie_apm_create();
        assert!(!apm.is_null());
        let render = [0.0; SAMPLES];
        let mut capture = [0.0; SAMPLES];
        let step = std::f32::consts::TAU * 175.0 / 48_000.0;
        unsafe {
            for frame in 0..16 {
                for (index, sample) in capture.iter_mut().enumerate() {
                    let phase = step * (frame * SAMPLES + index) as f32;
                    *sample = 0.04 * phase.sin();
                }
                assert_eq!(
                    bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), 10),
                    0
                );
                assert!((0.0..=1.0).contains(&bestie_apm_voice_probability(apm)));
                assert!(capture.iter().all(|v| v.abs() <= 1.0));
            }
            assert!(bestie_apm_voice_probability(apm) > 0.5);
            assert_ne!(
                bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), -1),
                0
            );
            assert_eq!(bestie_apm_voice_probability(apm), 0.0);
            assert_eq!(
                bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), 10),
                0
            );
            assert!(bestie_apm_voice_probability(apm) > 0.0);
            assert_eq!(bestie_apm_reset(apm), 0);
            assert_eq!(bestie_apm_voice_probability(apm), 0.0);
            capture.fill(0.0);
            assert_eq!(
                bestie_apm_process(apm, render.as_ptr(), capture.as_mut_ptr(), 10),
                0
            );
            assert_eq!(bestie_apm_voice_probability(apm), 0.0);
            bestie_apm_destroy(apm);
        }
    }
}
