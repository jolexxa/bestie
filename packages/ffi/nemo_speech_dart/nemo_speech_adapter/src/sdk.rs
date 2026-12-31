//! A model and all its borrowed handles stay on their owning thread.
use speech_worker::{Model, Output, Result};
use std::{
    ffi::{c_char, CStr, CString},
    mem::size_of,
    ptr::null_mut,
};

#[allow(
    non_snake_case,
    non_camel_case_types,
    non_upper_case_globals,
    dead_code,
    clippy::all
)]
mod ffi {
    include!(concat!(env!("OUT_DIR"), "/nemo.rs"));
}
use ffi::*;

unsafe fn last_error(message: *const c_char) -> CString {
    if message.is_null() {
        c"Speech model failed".to_owned()
    } else {
        CStr::from_ptr(message).to_owned()
    }
}

pub struct Text {
    pub content: CString,
    pub complete: bool,
}

pub struct Recognizer {
    model: *mut nemo_speech_asr_recognizer,
    stream: *mut nemo_speech_asr_stream,
}

fn streaming() -> nemo_speech_asr_streaming_config {
    nemo_speech_asr_streaming_config {
        size: size_of::<nemo_speech_asr_streaming_config>(),
        chunk_size: 0.16,
        ctc_left_padding: 1.92,
        ctc_right_padding: 0.32,
        // Seven 80 ms frames per encoder pass amortize CPU scheduling
        // overhead when other processes are competing for cores.
        rnnt_right_context: 6,
    }
}

fn endpointing() -> nemo_speech_asr_endpointing_config {
    nemo_speech_asr_endpointing_config {
        size: size_of::<nemo_speech_asr_endpointing_config>(),
        enable: true,
        vad_based: false,
        // Leave room for a breath and a quiet syllable between words.
        stop_history_eou_ms: 960,
    }
}

impl Recognizer {
    pub fn load(path: CString) -> Result<(Self, i32)> {
        let file = path
            .to_str()
            .map_err(|_| c"Invalid recognition model path".to_owned())?;
        if !std::path::Path::new(file).is_file() {
            return Err(c"Recognition model file not found".to_owned());
        }
        let model = nemo_speech_asr_model_config {
            size: size_of::<nemo_speech_asr_model_config>(),
            path: path.as_ptr(),
            ..Default::default()
        };
        let cpu = nemo_speech_asr_backend_config {
            size: size_of::<nemo_speech_asr_backend_config>(),
            gpu: -1,
        };
        let streaming = streaming();
        let endpoint = endpointing();
        let config = nemo_speech_asr_recognizer_config {
            size: size_of::<nemo_speech_asr_recognizer_config>(),
            backend: &cpu,
            model: &model,
            streaming: &streaming,
            endpointing: &endpoint,
            ..Default::default()
        };
        let mut recognizer = null_mut();
        unsafe {
            if nemo_speech_asr_create(&config, &mut recognizer) != 0 {
                return Err(last_error(nemo_speech_asr_last_error()));
            }
        }
        Ok((
            Self {
                model: recognizer,
                stream: null_mut(),
            },
            48000,
        ))
    }
}

impl Model<Vec<f32>, Text> for Recognizer {
    fn process(&mut self, input: Vec<f32>, reset: bool, output: &Output<Text>) -> Result<()> {
        unsafe {
            if reset {
                if !self.stream.is_null() {
                    nemo_speech_asr_stream_close(self.stream);
                }
                self.stream = null_mut();
                let mut opts = nemo_speech_asr_recognition_options_default();
                opts.interim_results = true;
                opts.enable_automatic_punctuation = true;
                if nemo_speech_asr_streaming_recognize(self.model, &opts, &mut self.stream) != 0 {
                    return Err(last_error(nemo_speech_asr_last_error()));
                }
            }
            let status = if input.is_empty() {
                nemo_speech_asr_stream_finish(self.stream)
            } else {
                nemo_speech_asr_stream_push_f32(self.stream, input.as_ptr(), input.len(), 48000)
            };
            if status != 0 {
                return Err(last_error(nemo_speech_asr_last_error()));
            }
            while !output.is_cancelled() {
                let mut result = null_mut();
                if nemo_speech_asr_stream_next(self.stream, &mut result) != 0 {
                    return Err(last_error(nemo_speech_asr_last_error()));
                }
                if result.is_null() {
                    break;
                }
                if output.is_cancelled() {
                    nemo_speech_asr_result_destroy(result);
                    break;
                }
                let complete = nemo_speech_asr_result_is_final(result);
                let source = nemo_speech_asr_result_transcript(result, 0);
                let content = if source.is_null() {
                    CString::default()
                } else {
                    CStr::from_ptr(source).to_owned()
                };
                nemo_speech_asr_result_destroy(result);
                if !output.push(Ok(Text { complete, content })) {
                    break;
                }
            }
        }
        Ok(())
    }
}
impl Drop for Recognizer {
    fn drop(&mut self) {
        unsafe {
            if !self.stream.is_null() {
                nemo_speech_asr_stream_close(self.stream)
            }
            nemo_speech_asr_destroy(self.model)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_breath_can_span_one_full_encoder_pass_without_ending_the_turn() {
        let step_ms = (streaming().rnnt_right_context + 1) * 80;
        let endpoint = endpointing();
        assert!(endpoint.enable);
        assert!(!endpoint.vad_based);
        assert!(step_ms <= 560);
        assert!(endpoint.stop_history_eou_ms >= 960);
        assert!(endpoint.stop_history_eou_ms > step_ms);
        assert!(endpoint.stop_history_eou_ms <= 2 * step_ms);
    }
}
