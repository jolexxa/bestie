//! Device-independent engine. Only the owner creates, controls and retires
//! tracks. The realtime callback only pulls already prepared audio.
use super::{clip::Clip, device::ffi::*};
use std::{collections::HashMap, ptr::null_mut, sync::Arc};

const CLIP_LIMIT: usize = 7;

pub struct Mixer {
    pub engine: *mut ma_engine,
    tracks: HashMap<u64, Track>,
    next: u64,
}

impl Mixer {
    pub unsafe fn new() -> Option<Self> {
        let mut config = ma_engine_config_init();
        config.noDevice = 1;
        config.channels = 1;
        config.sampleRate = 48_000;
        config.periodSizeInFrames = super::PERIOD_FRAMES;
        let mut engine = Box::new_uninit();
        if ma_engine_init(&config, engine.as_mut_ptr()) != 0 {
            return None;
        }
        Some(Self {
            engine: Box::into_raw(engine).cast(),
            tracks: HashMap::with_capacity(CLIP_LIMIT),
            next: 1,
        })
    }

    pub unsafe fn play(&mut self, clip: &Clip, volume: f32, looping: bool) -> u64 {
        if self.tracks.len() >= CLIP_LIMIT || !(0.0..=1.0).contains(&volume) {
            return 0;
        }
        let Some(track) = Track::start(self.engine, clip, volume, looping) else {
            return 0;
        };
        let id = self.next;
        self.next += 1;
        self.tracks.insert(id, track);
        id
    }

    pub fn track(&self, id: u64) -> Option<&Track> {
        self.tracks.get(&id)
    }

    pub fn control(&mut self, id: u64) -> Option<&mut Track> {
        self.tracks.get_mut(&id)
    }

    pub fn retire(&mut self, id: u64) {
        self.tracks.remove(&id);
    }
}

impl Drop for Mixer {
    fn drop(&mut self) {
        self.tracks.clear();
        unsafe {
            ma_engine_uninit(self.engine);
            drop(Box::from_raw(self.engine));
        }
    }
}

#[repr(C)]
pub struct TrackInfo {
    length: u64,
    position: u64,
    state: u32,
}

#[derive(Clone, Copy)]
enum Transport {
    Playing,
    Paused(u64),
    Stopping,
}

pub struct Track {
    sound: *mut ma_sound,
    buffer: *mut ma_audio_buffer_ref,
    samples: Arc<[f32]>,
    looping: bool,
    transport: Transport,
}

impl Track {
    unsafe fn start(
        engine: *mut ma_engine,
        clip: &Clip,
        volume: f32,
        looping: bool,
    ) -> Option<Self> {
        let mut buffer = Box::new_uninit();
        let mut sound = Box::new_uninit();
        if ma_audio_buffer_ref_init(
            ma_format_ma_format_f32,
            1,
            clip.0.as_ptr().cast(),
            clip.0.len() as u64,
            buffer.as_mut_ptr(),
        ) != 0
        {
            return None;
        }
        // The buffer constructor leaves its rate unspecified.
        (*buffer.as_mut_ptr()).sampleRate = 48_000;
        let mut flags =
            ma_sound_flags_MA_SOUND_FLAG_NO_SPATIALIZATION | ma_sound_flags_MA_SOUND_FLAG_NO_PITCH;
        if looping {
            flags |= ma_sound_flags_MA_SOUND_FLAG_LOOPING;
        }
        if ma_sound_init_from_data_source(
            engine,
            buffer.as_mut_ptr().cast(),
            flags as ma_uint32,
            null_mut(),
            sound.as_mut_ptr(),
        ) != 0
        {
            ma_audio_buffer_ref_uninit(buffer.as_mut_ptr());
            return None;
        }
        let track = Track {
            sound: Box::into_raw(sound).cast(),
            buffer: Box::into_raw(buffer).cast(),
            samples: clip.0.clone(),
            looping,
            transport: Transport::Playing,
        };
        ma_sound_set_fade_in_pcm_frames(track.sound, volume, volume, 0);
        if ma_sound_start(track.sound) != 0 {
            return None;
        }
        Some(track)
    }

    pub unsafe fn info(&self) -> TrackInfo {
        let length = self.samples.len() as u64;
        let time = ma_sound_get_time_in_pcm_frames(self.sound);
        let mut position = if self.looping {
            time % length
        } else {
            time.min(length)
        };
        let state = match self.transport {
            Transport::Paused(frame) => {
                position = frame;
                1
            }
            _ if ma_sound_at_end(self.sound) != 0 || position == length => {
                position = length;
                3
            }
            Transport::Stopping if ma_sound_is_playing(self.sound) == 0 => 3,
            Transport::Playing => 0,
            Transport::Stopping => 2,
        };
        TrackInfo {
            length,
            position,
            state,
        }
    }

    pub unsafe fn pause(&mut self) -> bool {
        if !matches!(self.transport, Transport::Playing) || ma_sound_stop(self.sound) != 0 {
            return false;
        }
        self.transport = Transport::Paused(self.info().position);
        true
    }

    pub unsafe fn resume(&mut self) -> bool {
        if !matches!(self.transport, Transport::Paused(_)) || ma_sound_start(self.sound) != 0 {
            return false;
        }
        self.transport = Transport::Playing;
        true
    }

    pub unsafe fn seek(&mut self, position: u64) -> bool {
        if matches!(self.transport, Transport::Stopping)
            || position >= self.samples.len() as u64
            || ma_sound_seek_to_pcm_frame(self.sound, position) != 0
        {
            return false;
        }
        if let Transport::Paused(frame) = &mut self.transport {
            *frame = position;
        }
        true
    }

    pub unsafe fn gain(&self, volume: f32, frames: u64) -> bool {
        if matches!(self.transport, Transport::Stopping)
            || !(0.0..=1.0).contains(&volume)
            || frames > u32::MAX as u64
        {
            return false;
        }
        let from = if frames == 0 { volume } else { -1.0 };
        ma_sound_set_fade_in_pcm_frames(self.sound, from, volume, frames);
        true
    }

    pub unsafe fn stop(&mut self, frames: u64) -> bool {
        if frames > u32::MAX as u64 {
            return false;
        }
        let status = match self.transport {
            Transport::Playing if frames > 0 => {
                ma_sound_stop_with_fade_in_pcm_frames(self.sound, frames)
            }
            _ => ma_sound_stop(self.sound),
        };
        if status != 0 {
            return false;
        }
        self.transport = Transport::Stopping;
        true
    }
}

impl Drop for Track {
    fn drop(&mut self) {
        unsafe {
            ma_sound_uninit(self.sound);
            ma_audio_buffer_ref_uninit(self.buffer);
            drop(Box::from_raw(self.sound));
            drop(Box::from_raw(self.buffer));
        }
    }
}
