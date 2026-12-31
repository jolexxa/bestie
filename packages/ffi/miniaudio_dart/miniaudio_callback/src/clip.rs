//! Prepared effects use mono 48 kHz little-endian PCM. RIFF metadata is optional.
use std::sync::Arc;

pub struct Clip(pub Arc<[f32]>);

fn number(bytes: &[u8]) -> Option<usize> {
    Some(u32::from_le_bytes(bytes.get(..4)?.try_into().ok()?) as usize)
}

impl Clip {
    pub fn parse(bytes: &[u8]) -> Option<Self> {
        if bytes.get(..4)? != b"RIFF"
            || number(&bytes[4..])?.checked_add(8)? != bytes.len()
            || bytes.get(8..12)? != b"WAVE"
        {
            return None;
        }
        let mut chunks = &bytes[12..];
        let mut format = None;
        let mut pcm = None;
        while !chunks.is_empty() {
            let id = chunks.get(..4)?;
            let length = number(&chunks[4..])?;
            let body = chunks.get(8..8 + length)?;
            match id {
                b"fmt " => format = Some(body),
                b"data" => pcm = Some(body),
                _ => (),
            }
            chunks = chunks.get(8 + length + (length & 1)..)?;
        }
        let format = format?;
        if format.get(..4)? != [1, 0, 1, 0]
            || number(&format[4..])? != 48_000
            || number(&format[8..])? != 96_000
            || format.get(12..16)? != [2, 0, 16, 0]
        {
            return None;
        }
        let pcm = pcm?;
        let (pairs, tail) = pcm.as_chunks::<2>();
        if pairs.is_empty() || !tail.is_empty() {
            return None;
        }
        let samples = pairs
            .iter()
            .map(|&pair| i16::from_le_bytes(pair) as f32 / 32768.)
            .collect();
        Some(Self(samples))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn clip() -> Vec<u8> {
        let mut wav = b"RIFF\0\0\0\0WAVEfmt \x10\0\0\0\x01\0\x01\0".to_vec();
        wav.extend(48000_u32.to_le_bytes());
        wav.extend(96000_u32.to_le_bytes());
        wav.extend(b"\x02\0\x10\0JUNK\x01\0\0\0X\0data\x06\0\0\0\0\x80\0\0\0\x40");
        let length = (wav.len() - 8) as u32;
        wav[4..8].copy_from_slice(&length.to_le_bytes());
        wav
    }

    #[test]
    fn skips_padded_metadata_and_normalizes_signed_samples() {
        assert_eq!(Clip::parse(&clip()).unwrap().0.as_ref(), &[-1., 0., 0.5]);
    }

    #[test]
    fn rejects_partial_invalid_and_noncanonical_clips() {
        let bytes = clip();
        for n in 0..bytes.len() {
            assert!(Clip::parse(&bytes[..n]).is_none());
        }
        for offset in [0, 4, 8, 12, 16, 20, 22, 24, 28, 32, 34, 40, 46, 50] {
            let mut bad = bytes.clone();
            bad[offset] ^= 1;
            assert!(Clip::parse(&bad).is_none());
        }
    }
}
