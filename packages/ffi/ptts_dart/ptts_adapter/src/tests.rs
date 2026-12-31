use super::*;
use speech_worker::{Model, Output};
use std::time::{Duration, Instant};

struct TestVoice;

impl Model<Utterance, Audio> for TestVoice {
    fn process(&mut self, input: Utterance, _: bool, output: &Output<Audio>) -> Result<()> {
        if input.text == "fail" {
            return Err(c"Cannot synthesize".to_owned());
        }
        let mut tempo = tempo::Tempo::new(24000, input.speed)?;
        if input.text == "tone" {
            let samples: Vec<_> = (0..24000)
                .map(|i| (std::f32::consts::TAU * (i % 120) as f32 / 120.).sin() * 0.5)
                .collect();
            for part in samples.chunks(473) {
                if !tempo.write(part, output) {
                    return Ok(());
                }
            }
            tempo.finish(output);
            return Ok(());
        }
        let sample = if input.voice == std::path::Path::new("Tilly") {
            0.5
        } else {
            -0.5
        };
        let count = if input.text == "long" { 1024 } else { 1 };
        for _ in 0..count {
            if !tempo.write(&[sample; CHUNK], output) {
                return Ok(());
            }
        }
        tempo.finish(output);
        Ok(())
    }
}

fn create() -> *mut Adapter {
    let (worker, rate) = Worker::start("test", 2, || Ok((TestVoice, 24000))).unwrap();
    Box::into_raw(Box::new(Adapter {
        worker,
        rate,
        message: CString::default(),
    }))
}

unsafe fn read(state: *mut Adapter, samples: &mut [f32; CHUNK]) -> i32 {
    let start = Instant::now();
    loop {
        let status = unsafe { ptts_adapter_read(state, samples.as_mut_ptr(), CHUNK) };
        if status != 0 {
            return status;
        }
        assert!(start.elapsed() < Duration::from_secs(5));
        std::thread::yield_now();
    }
}

#[test]
fn utterances_keep_their_own_voice_and_end_marker() {
    let state = create();
    let mut samples = [0.; CHUNK];
    unsafe {
        assert_eq!(ptts_adapter_rate(state), 24000);
        assert_eq!(ptts_adapter_read(state, samples.as_mut_ptr(), CHUNK), 0);
        assert!(ptts_adapter_speak_at_speed(
            state,
            c"hi".as_ptr(),
            c"Tilly".as_ptr(),
            1.0
        ));
        assert!(ptts_adapter_speak_at_speed(
            state,
            c"hello".as_ptr(),
            c"Grub".as_ptr(),
            1.0
        ));
        for sample in [0.5, -0.5] {
            assert_eq!(read(state, &mut samples), CHUNK as i32);
            assert_eq!(samples, [sample; CHUNK]);
            assert_eq!(read(state, &mut samples), -1);
        }
        ptts_adapter_close(state);
    }
}

#[test]
fn cancellation_drops_unread_audio_before_the_next_voice() {
    let state = create();
    let mut samples = [0.; CHUNK];
    unsafe {
        assert!(ptts_adapter_speak_at_speed(
            state,
            c"long".as_ptr(),
            c"Tilly".as_ptr(),
            0.75,
        ));
        let first = read(state, &mut samples);
        assert!((1..=CHUNK as i32).contains(&first));
        assert!(samples[..first as usize].iter().all(|sample| *sample > 0.));
        ptts_adapter_cancel(state);
        assert!(ptts_adapter_speak_at_speed(
            state,
            c"hi".as_ptr(),
            c"Grub".as_ptr(),
            1.0
        ));
        assert_eq!(read(state, &mut samples), CHUNK as i32);
        assert_eq!(samples, [-0.5; CHUNK]);
        assert_eq!(read(state, &mut samples), -1);
        ptts_adapter_close(state);
    }
}

#[test]
fn invalid_buffers_and_synthesis_failures_leave_a_message() {
    let state = create();
    let mut samples = [0.; CHUNK];
    unsafe {
        assert_eq!(
            ptts_adapter_read(state, samples.as_mut_ptr(), CHUNK - 1),
            -2
        );
        assert_eq!(ptts_adapter_read(state, ptr::null_mut(), CHUNK), -2);
        assert_eq!(
            CStr::from_ptr(ptts_adapter_message(state)),
            c"Invalid output buffer"
        );
        assert!(ptts_adapter_speak_at_speed(
            state,
            c"fail".as_ptr(),
            c"Tilly".as_ptr(),
            1.0
        ));
        assert_eq!(read(state, &mut samples), -2);
        assert_eq!(
            CStr::from_ptr(ptts_adapter_message(state)),
            c"Cannot synthesize"
        );
        ptts_adapter_close(state);
    }
}

#[test]
fn invalid_text_never_reaches_the_worker() {
    let state = create();
    let mut error = [0; 64];
    unsafe {
        for value in [ptr::null(), c"".as_ptr(), c"\xff".as_ptr()] {
            assert!(
                ptts_adapter_open(value, c"Tilly".as_ptr(), error.as_mut_ptr(), error.len())
                    .is_null()
            );
            assert_eq!(CStr::from_ptr(error.as_ptr()), c"Expected nonempty UTF-8");
            assert!(!ptts_adapter_speak_at_speed(
                state,
                value,
                c"Tilly".as_ptr(),
                1.0
            ));
            assert!(!ptts_adapter_speak_at_speed(
                state,
                c"hi".as_ptr(),
                value,
                1.0
            ));
        }
        ptts_adapter_close(state);
        ptts_adapter_close(ptr::null_mut());
    }
}

#[test]
fn speed_changes_duration_without_shifting_pitch() {
    let state = create();
    let mut samples = [0.; CHUNK];
    unsafe {
        for speed in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0] {
            assert!(ptts_adapter_speak_at_speed(
                state,
                c"tone".as_ptr(),
                c"Tilly".as_ptr(),
                speed
            ));
            let mut audio = Vec::new();
            loop {
                let count = read(state, &mut samples);
                if count == -1 {
                    break;
                }
                assert!((1..=CHUNK as i32).contains(&count));
                audio.extend_from_slice(&samples[..count as usize]);
            }
            let frames = audio.len() as f32;
            let expected = 24000. / speed;
            assert!((frames - expected).abs() < 240., "{speed}: {frames} frames");
            let crossings = audio.windows(2).filter(|w| w[0] < 0. && w[1] >= 0.).count();
            let hz = crossings as f32 * 24000. / frames;
            assert!((hz - 200.).abs() < 5., "{speed}: {hz} Hz");
        }
        ptts_adapter_close(state);
    }
}

#[test]
fn invalid_speed_never_reaches_the_worker() {
    let state = create();
    unsafe {
        for speed in [f32::NAN, f32::INFINITY, f32::NEG_INFINITY, 0.74, 2.01] {
            assert!(!ptts_adapter_speak_at_speed(
                state,
                c"test".as_ptr(),
                c"Tilly".as_ptr(),
                speed
            ));
        }
        ptts_adapter_close(state);
    }
}

#[test]
fn error_truncation_keeps_whole_utf8_characters() {
    let mut error = [1; 5];
    unsafe {
        write_error(ptr::null_mut(), 0, c"abc");
        write_error(error.as_mut_ptr(), 0, c"abc");
        assert_eq!(error[0], 1);
        write_error(error.as_mut_ptr(), 3, c"aé!");
        assert_eq!(CStr::from_ptr(error.as_ptr()), c"a");
        write_error(error.as_mut_ptr(), 4, c"aé!");
        assert_eq!(CStr::from_ptr(error.as_ptr()), c"aé");
    }
}
