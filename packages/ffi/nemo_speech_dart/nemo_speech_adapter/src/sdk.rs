//! A model and all its borrowed handles stay on their owning thread.
use crate::pcm;
use crate::synthesis::SynthesisThreads;
use crate::worker::{Model, Output, Result};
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

impl Recognizer {
    pub fn load(path: CString) -> Result<(Self, i32)> {
        let model = nemo_speech_asr_model_config {
            size: size_of::<nemo_speech_asr_model_config>(),
            path: path.as_ptr(),
            ..Default::default()
        };
        let cpu = nemo_speech_asr_backend_config {
            size: size_of::<nemo_speech_asr_backend_config>(),
            gpu: -1,
        };
        let streaming = nemo_speech_asr_streaming_config {
            size: size_of::<nemo_speech_asr_streaming_config>(),
            chunk_size: 0.16,
            ctc_left_padding: 1.92,
            ctc_right_padding: 0.32,
            rnnt_right_context: 1,
        };
        let endpoint = nemo_speech_asr_endpointing_config {
            size: size_of::<nemo_speech_asr_endpointing_config>(),
            enable: true,
            vad_based: false,
            stop_history_eou_ms: 560,
        };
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
            loop {
                let mut result = null_mut();
                if nemo_speech_asr_stream_next(self.stream, &mut result) != 0 {
                    return Err(last_error(nemo_speech_asr_last_error()));
                }
                if result.is_null() {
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

pub struct Synthesizer(*mut nemo_speech_tts_synthesizer);
impl Synthesizer {
    pub fn load(
        tts: CString,
        codec: CString,
        tokenizer: CString,
        seed: i32,
    ) -> Result<(Self, i32)> {
        let model = nemo_speech_tts_model_config {
            size: size_of::<nemo_speech_tts_model_config>(),
            magpie_model: tts.as_ptr(),
            codec_model: codec.as_ptr(),
            tokenizer_model_dir: tokenizer.as_ptr(),
            ..Default::default()
        };
        unsafe {
            let mut runtime = nemo_speech_tts_runtime_config_default();
            if seed >= 0 {
                runtime.seed = seed;
            }
            let available = std::thread::available_parallelism().map_or(4, |count| count.get());
            let threads = SynthesisThreads::new(available);
            runtime.threads = threads.decoder;
            runtime.codec_threads = threads.codec;
            // Choose the most likely audio token at each step for faithful readback.
            runtime.top_k = 1;
            let config = nemo_speech_tts_synthesizer_config {
                size: size_of::<nemo_speech_tts_synthesizer_config>(),
                model: &model,
                runtime: &runtime,
                ..Default::default()
            };
            let mut speaker = null_mut();
            if nemo_speech_tts_create(&config, &mut speaker) != 0 {
                return Err(last_error(nemo_speech_tts_last_error()));
            }
            Ok((Self(speaker), nemo_speech_tts_sample_rate(speaker)))
        }
    }
}
impl Model<CString, Vec<f32>> for Synthesizer {
    fn process(&mut self, text: CString, _reset: bool, output: &Output<Vec<f32>>) -> Result<()> {
        unsafe {
            let opts = nemo_speech_tts_synthesis_options_default();
            let mut stats = nemo_speech_tts_synthesis_stats_default();
            let status = nemo_speech_tts_synthesize_text(
                self.0,
                &opts,
                text.as_ptr(),
                Some(pcm::receive),
                std::ptr::from_ref(output).cast_mut().cast(),
                &mut stats,
            );
            if status != 0 {
                return Err(last_error(nemo_speech_tts_last_error()));
            }
        }
        output.push(Ok(Vec::new()));
        Ok(())
    }
}
impl Drop for Synthesizer {
    fn drop(&mut self) {
        unsafe { nemo_speech_tts_destroy(self.0) }
    }
}
