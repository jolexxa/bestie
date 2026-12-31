use super::*;
use speech_worker::{Model, Output};
use std::time::{Duration, Instant};

struct TestVoice;

impl Model<Utterance, Audio> for TestVoice {
    fn process(&mut self, input: Utterance, _: bool, output: &Output<Audio>) -> Result<()> {
        if input.text == "fail" {
            return Err(c"Cannot synthesize".to_owned());
        }
        let sample = if input.voice == std::path::Path::new("Tilly") {
            0.5
        } else {
            -0.5
        };
        let count = if input.text == "long" { 1024 } else { 1 };
        for _ in 0..count {
            if !output.push(Ok(Audio::Samples(Box::new([sample; CHUNK])))) {
                return Ok(());
            }
        }
        output.push(Ok(Audio::Finished));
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
        assert!(ptts_adapter_speak(state, c"hi".as_ptr(), c"Tilly".as_ptr()));
        assert!(ptts_adapter_speak(
            state,
            c"hello".as_ptr(),
            c"Grub".as_ptr()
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
        assert!(ptts_adapter_speak(
            state,
            c"long".as_ptr(),
            c"Tilly".as_ptr()
        ));
        assert_eq!(read(state, &mut samples), CHUNK as i32);
        ptts_adapter_cancel(state);
        assert!(ptts_adapter_speak(state, c"hi".as_ptr(), c"Grub".as_ptr()));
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
        assert!(ptts_adapter_speak(
            state,
            c"fail".as_ptr(),
            c"Tilly".as_ptr()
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
            assert!(!ptts_adapter_speak(state, value, c"Tilly".as_ptr()));
            assert!(!ptts_adapter_speak(state, c"hi".as_ptr(), value));
        }
        ptts_adapter_close(state);
        ptts_adapter_close(ptr::null_mut());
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
