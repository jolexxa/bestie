use ptts::checkpoint::{Checkpoint, ResolveOptions};
use ptts::preprocess::Lang;
use ptts::synth::{DeviceKind, Quant, Synth};
use speech_worker::{Model, Output, Result};
use std::ffi::CString;
use std::path::PathBuf;
use xn::threadpool::{PoolConfig, start_pool_with};

pub const CHUNK: usize = 1024;
const VOICE: &str = "selected";

pub struct Utterance {
    pub text: String,
    pub voice: PathBuf,
}

pub enum Audio {
    Samples(Box<[f32]>),
    Finished,
}

pub struct Synthesizer {
    engine: Synth,
    voice: PathBuf,
}

fn failure(error: ptts::Error) -> CString {
    CString::new(error.to_string()).unwrap_or_else(|_| c"Speech synthesis failed".to_owned())
}

impl Synthesizer {
    pub fn load(model: PathBuf, voice: PathBuf) -> Result<(Self, i32)> {
        // Keep parallelism inside the generation and decoder threads. Resident
        // operator pools would outlive the session and its dynamic library.
        tokenizers::utils::parallelism::set_parallelism(false);
        start_pool_with(
            PoolConfig {
                workers: 0,
                spin_budget: Some(0),
            },
            |_| unreachable!("no resident workers"),
        );
        let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
        let checkpoint = Checkpoint::resolve(
            model,
            ResolveOptions {
                quant: Quant::Q80,
                weights: Some("model.q8.gguf"),
            },
        )
        .map_err(failure)?;
        let engine = checkpoint
            .builder(Lang::En)
            .device(DeviceKind::Cpu)
            .inline_decode(cores == 1)
            .add_voice(VOICE, &voice)
            .voice(VOICE)
            .build()
            .map_err(failure)?;
        let rate = engine.sample_rate() as i32;
        Ok((Self { engine, voice }, rate))
    }
}

impl Model<Utterance, Audio> for Synthesizer {
    fn process(&mut self, input: Utterance, _: bool, output: &Output<Audio>) -> Result<()> {
        if self.voice != input.voice {
            self.engine
                .add_voice_file(VOICE, &input.voice)
                .map_err(failure)?;
            self.voice = input.voice;
        }
        let stream = self.engine.stream(&input.text).map_err(failure)?;
        for samples in stream {
            let samples = samples.map_err(failure)?;
            for chunk in samples.chunks(CHUNK) {
                if output.is_cancelled() || !output.push(Ok(Audio::Samples(chunk.into()))) {
                    return Ok(());
                }
            }
        }
        output.push(Ok(Audio::Finished));
        Ok(())
    }
}
