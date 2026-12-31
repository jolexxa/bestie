//! One native producer and one Dart consumer share capture and render
//! samples. Playback travels in the opposite direction.

// The engine and hardware need the same block size so a transport
// change cannot replay a partial block from the previous position.
#[cfg(feature = "native")]
const PERIOD_FRAMES: u32 = 480;

#[cfg(feature = "native")]
mod device;

#[cfg(feature = "native")]
mod mixer;

#[cfg(any(test, feature = "native"))]
mod clip;

#[cfg(any(test, feature = "native"))]
mod endpoints;

#[cfg(any(test, feature = "native"))]
mod permission;

#[cfg(any(test, feature = "native"))]
mod audio {
    use std::sync::atomic::{
        AtomicU64, AtomicUsize,
        Ordering::{Acquire, Relaxed, Release},
    };
    use std::time::Instant;

    // Absorb up to 1.36 seconds of scheduler delay at 48 kHz without
    // increasing playback latency or delaying the first capture read.
    const CAPTURE_CAPACITY: usize = 65_536;
    const PLAYBACK_CAPACITY: usize = 16_384;

    #[derive(Default)]
    struct Sample {
        pcm: AtomicU64,
        epoch: AtomicU64,
    }

    /// One side publishes a batch with release ordering. The opposite side
    /// acquires its boundary before loading any of the samples it covers.
    struct Ring {
        data: Box<[Sample]>,
        head: AtomicUsize,
        tail: AtomicUsize,
    }
    impl Ring {
        fn new(capacity: usize) -> Self {
            Self {
                data: (0..capacity).map(|_| Sample::default()).collect(),
                head: AtomicUsize::new(0),
                tail: AtomicUsize::new(0),
            }
        }
        fn at(&self, index: usize) -> &Sample {
            &self.data[index % self.data.len()]
        }
        fn pending(&self) -> usize {
            self.head
                .load(Acquire)
                .wrapping_sub(self.tail.load(Acquire))
        }
        fn space(&self) -> usize {
            self.data.len().saturating_sub(self.pending())
        }
    }

    #[repr(C)]
    #[derive(Default)]
    pub struct Levels {
        pub position: u64,
        pub timestamp_ns: u64,
        pub lost_frames: u64,
        pub silence_frames: u64,
        pub queued: u32,
        pub delay_ms: u32,
    }

    pub struct Duplex {
        input: Ring,
        output: Ring,
        capture_epoch: AtomicU64,
        discard_until: AtomicUsize,
        elapsed: Instant,
        position: AtomicU64,
        timestamp: AtomicU64,
        dropped: AtomicU64,
        silence: AtomicU64,
    }

    impl Duplex {
        pub fn new(muted: bool) -> Self {
            Self {
                input: Ring::new(CAPTURE_CAPACITY),
                output: Ring::new(PLAYBACK_CAPACITY),
                capture_epoch: AtomicU64::new(muted as u64),
                discard_until: AtomicUsize::new(0),
                elapsed: Instant::now(),
                position: AtomicU64::new(0),
                timestamp: AtomicU64::new(0),
                dropped: AtomicU64::new(0),
                silence: AtomicU64::new(0),
            }
        }

        pub fn mute(&self, muted: bool) {
            let next = self.capture_epoch.load(Relaxed).wrapping_add(2) & !1;
            self.capture_epoch.store(next | muted as u64, Release);
        }

        // Only the playback consumer changes its tail. New samples written
        // after this snapshot remain queued for the next reply.
        pub fn flush(&self) {
            self.discard_until
                .store(self.output.head.load(Acquire), Release);
        }

        /// The capture consumer skips through the last published pair,
        /// including any partial frame immediately before a gap.
        pub fn discard_capture(&self) {
            let head = self.input.head.load(Acquire);
            self.input.tail.store(head, Release);
        }

        pub fn write(&self, samples: &[f32]) -> usize {
            let ring = &self.output;
            let start = ring.head.load(Relaxed);
            let n = samples.len().min(ring.space());
            for (i, value) in samples.iter().take(n).enumerate() {
                ring.at(start.wrapping_add(i))
                    .pcm
                    .store(value.to_bits() as u64, Relaxed);
            }
            ring.head.store(start.wrapping_add(n), Release);
            n
        }

        pub fn read(&self, mic: &mut [f32], rendered: &mut [f32]) -> bool {
            let ring = &self.input;
            let n = mic.len();
            if ring.pending() < n {
                return false;
            }
            let start = ring.tail.load(Relaxed);
            let active = self.capture_epoch.load(Acquire);
            for (i, (input, reference)) in mic.iter_mut().zip(rendered).enumerate() {
                let frame = ring.at(start.wrapping_add(i));
                let bits = frame.pcm.load(Relaxed);
                *input = if frame.epoch.load(Relaxed) == active {
                    f32::from_bits(bits as u32)
                } else {
                    0.
                };
                *reference = f32::from_bits((bits >> 32) as u32);
            }
            ring.tail.store(start.wrapping_add(n), Release);
            true
        }

        pub fn levels(&self) -> Levels {
            Levels {
                position: self.position.load(Acquire),
                timestamp_ns: self.timestamp.load(Acquire),
                lost_frames: self.dropped.load(Acquire),
                silence_frames: self.silence.load(Acquire),
                queued: self.output.pending() as u32,
                delay_ms: 0,
            }
        }

        #[cfg(test)]
        pub fn process(&self, mic: &[f32], out: &mut [f32]) {
            out.fill(0.);
            self.mix(mic, out, true);
        }

        pub fn suppressed(&self, hands_free: bool) -> bool {
            !hands_free && self.capture_epoch.load(Acquire) & 1 == 0
        }

        /// The same capture generation gates the speaker and the microphone.
        pub fn mix(&self, mic: &[f32], out: &mut [f32], hands_free: bool) {
            let epoch = self.capture_epoch.load(Acquire);
            if !hands_free && epoch & 1 == 0 {
                out.fill(0.);
                self.render(mic, out, epoch, 0);
                return;
            }
            // Acquiring a replacement reply also acquires the flush that
            // preceded it. A later flush can only shrink this batch.
            let end = self.output.head.load(Acquire);
            self.render(mic, out, epoch, end);
        }

        fn render(&self, mic: &[f32], out: &mut [f32], epoch: u64, end: usize) {
            let discard = self.discard_until.load(Acquire);
            let old = self.output.tail.load(Relaxed);
            let tail = old.max(discard);
            let play = end.saturating_sub(tail).min(out.len());
            let head = self.input.head.load(Relaxed);
            let save = out.len().min(self.input.space());
            for (i, output) in out.iter_mut().enumerate() {
                if i < play {
                    let bits = self.output.at(tail.wrapping_add(i)).pcm.load(Relaxed);
                    *output += f32::from_bits(bits as u32);
                }
                *output = output.clamp(-1., 1.);
                let bits = output.to_bits() as u64;
                if i < save {
                    let input = if epoch & 1 == 0 {
                        mic.get(i).copied().unwrap_or(0.)
                    } else {
                        0.
                    };
                    let sample = self.input.at(head.wrapping_add(i));
                    sample
                        .pcm
                        .store((bits << 32) | input.to_bits() as u64, Relaxed);
                    sample.epoch.store(epoch, Relaxed);
                }
            }
            self.output.tail.store(tail.wrapping_add(play), Release);
            self.silence.fetch_add((out.len() - play) as u64, Relaxed);
            self.input.head.store(head.wrapping_add(save), Release);
            self.dropped.fetch_add((out.len() - save) as u64, Release);
            self.timestamp
                .store(self.elapsed.elapsed().as_nanos() as u64, Release);
            self.position.fetch_add(out.len() as u64, Release);
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn reference_includes_all_tracks_after_clipping() {
            let d = Duplex::new(false);
            d.write(&[0.6, -0.7, 0.25]);
            let mut out = [0.7, -0.8, 0.25, 0.1];
            d.mix(&[0.2; 4], &mut out, true);
            assert_eq!(out, [1., -1., 0.5, 0.1]);
            let mut reference = [0.; 4];
            assert!(d.read(&mut [0.; 4], &mut reference));
            assert_eq!(reference, out);
            assert_eq!(d.levels().silence_frames, 1);
        }

        #[test]
        fn talk_mutes_every_track_until_capture_is_closed() {
            let d = Duplex::new(false);
            assert!(d.suppressed(false));
            d.write(&[0.5]);
            let mut out = [0.7; 4];
            d.mix(&[0.8; 4], &mut out, false);
            assert_eq!(out, [0.; 4]);
            let mut mic = [0.; 4];
            let mut reference = [1.; 4];
            assert!(d.read(&mut mic, &mut reference));
            assert_eq!(mic, [0.8; 4]);
            assert_eq!(reference, out);
            d.mute(true);
            assert!(!d.suppressed(false));
            d.mix(&[], &mut out, false);
            assert_eq!(out, [0.5, 0., 0., 0.]);
        }

        #[test]
        fn reference_contains_only_submitted_frames_and_silence() {
            let d = Duplex::new(false);
            let mut out = [0.; 5];
            assert_eq!(d.write(&[0.1, 0.5]), 2);
            d.process(&[0.2; 5], &mut out);
            assert_eq!(out, [0.1, 0.5, 0., 0., 0.]);
            let mut input = [0.; 5];
            let mut reference = [0.; 5];
            assert!(d.read(&mut input, &mut reference));
            assert_eq!(out, reference);
            assert_eq!(input, [0.2; 5]);
            assert_eq!(d.levels().position, 5);
            assert_eq!(d.levels().silence_frames, 3);
            assert!(!d.read(&mut input, &mut reference));
        }

        #[test]
        fn unmute_cannot_resurrect_buffered_microphone_samples() {
            let d = Duplex::new(false);
            d.write(&[0.3; 3]);
            d.process(&[0.9], &mut [0.]);
            d.mute(true);
            d.process(&[0.9], &mut [0.]);
            d.mute(false);
            d.process(&[0.5], &mut [0.]);
            let mut input = [0.; 3];
            let mut reference = [0.; 3];
            assert!(d.read(&mut input, &mut reference));
            assert_eq!(reference, [0.3; 3]);
            assert_eq!(input, [0., 0., 0.5]);
        }

        #[test]
        fn interrupt_discards_only_old_playback() {
            let d = Duplex::new(false);
            d.write(&[0.7; 200]);
            d.flush();
            d.write(&[0.1; 20]);
            let mut out = [0.; 128];
            d.process(&[], &mut out);
            assert_eq!(&out[..20], &[0.1; 20]);
            assert_eq!(&out[20..], &[0.; 108]);
            assert_eq!(d.levels().queued, 0);
        }

        #[test]
        fn flush_during_callback_keeps_the_replacement_for_the_next_batch() {
            let d = Duplex::new(false);
            d.write(&[0.7; 2]);
            let end = d.output.head.load(Acquire);
            d.write(&[0.8; 2]);
            d.flush();
            d.write(&[0.1; 3]);

            let mut out = [0.; 4];
            d.render(&[], &mut out, 0, end);
            assert_eq!(out, [0.; 4]);
            assert_eq!(d.levels().queued, 3);
            d.process(&[], &mut out);
            assert_eq!(out, [0.1, 0.1, 0.1, 0.]);
            assert_eq!(d.levels().queued, 0);
            let mut reference = [1.; 8];
            assert!(d.read(&mut [0.; 8], &mut reference));
            assert_eq!(reference, [0., 0., 0., 0., 0.1, 0.1, 0.1, 0.]);
        }

        #[test]
        fn overflow_drops_whole_pairs_and_recovers_after_wraparound() {
            let d = Duplex::new(false);
            assert_eq!(d.write(&[0.1; PLAYBACK_CAPACITY + 1]), PLAYBACK_CAPACITY);
            let frames = CAPTURE_CAPACITY / 480 + 1;
            for _ in 0..frames {
                d.process(&[0.2; 480], &mut [0.; 480]);
            }
            let lost = (frames * 480 - CAPTURE_CAPACITY) as u64;
            assert_eq!(d.levels().lost_frames, lost);
            assert_eq!(d.write(&[0.8; 257]), 257);
            d.discard_capture();
            assert!(!d.read(&mut [0.; 1], &mut [0.; 1]));
            let mut out = [0.; 257];
            d.process(&[0.4; 257], &mut out);
            assert_eq!(out, [0.8; 257]);
            let mut mic = [0.; 257];
            let mut reference = [0.; 257];
            assert!(d.read(&mut mic, &mut reference));
            assert_eq!(mic, [0.4; 257]);
            assert_eq!(reference, out);
            assert_eq!(d.levels().lost_frames, lost);
        }

        #[test]
        fn queued_playback_survives_a_quarter_second_without_refilling() {
            let d = Duplex::new(false);
            assert_eq!(d.write(&[0.4; 12_000]), 12_000);
            for _ in 0..25 {
                let mut out = [0.; 480];
                d.process(&[], &mut out);
                assert_eq!(out, [0.4; 480]);
            }
            assert_eq!(d.levels().silence_frames, 0);
            assert_eq!(d.levels().queued, 0);
        }

        #[test]
        fn a_one_second_stall_preserves_all_capture_pairs() {
            let d = Duplex::new(false);
            for i in 0..100 {
                d.process(&[i as f32; 480], &mut [0.; 480]);
            }
            assert_eq!(d.levels().lost_frames, 0);
            for i in 0..100 {
                let mut mic = [0.; 480];
                assert!(d.read(&mut mic, &mut [0.; 480]));
                assert_eq!(mic, [i as f32; 480]);
            }
        }
    }
}
