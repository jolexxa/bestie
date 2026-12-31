use crate::synthesis::{Audio, CHUNK};
use libsonic::SonicStream;
use speech_worker::{Output, Result};

/// One sentence. Keep pitch analysis continuous across model chunks and
/// discard the buffered tail when the listener interrupts.
pub enum Tempo {
    Original,
    Adjusted(SonicStream),
}

impl Tempo {
    pub fn new(rate: u32, speed: f32) -> Result<Self> {
        if speed == 1.0 {
            return Ok(Self::Original);
        }
        let mut stream =
            SonicStream::new(rate, 1).map_err(|_| c"Unsupported speech sample rate".to_owned())?;
        stream.set_speed(speed);
        Ok(Self::Adjusted(stream))
    }

    pub fn write(&mut self, samples: &[f32], output: &Output<Audio>) -> bool {
        for chunk in samples.chunks(CHUNK) {
            if output.is_cancelled() {
                return false;
            }
            let delivered = match self {
                Self::Original => output.push(Ok(Audio::Samples(chunk.into()))),
                Self::Adjusted(stream) => {
                    stream.write_f32(chunk);
                    drain(stream, output)
                }
            };
            if !delivered {
                return false;
            }
        }
        true
    }

    pub fn finish(self, output: &Output<Audio>) {
        if let Self::Adjusted(mut stream) = self {
            stream.flush();
            if !drain(&mut stream, output) {
                return;
            }
        }
        output.push(Ok(Audio::Finished));
    }
}

fn drain(stream: &mut SonicStream, output: &Output<Audio>) -> bool {
    while stream.available_frames() > 0 {
        let samples = stream.read_f32(CHUNK);
        if !output.push(Ok(Audio::Samples(samples.into_boxed_slice()))) {
            return false;
        }
    }
    true
}
