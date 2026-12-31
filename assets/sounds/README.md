# Ripple Trio call sounds

Use RIFF/WAVE files with one 48 kHz channel of signed 16-bit little-endian
PCM (format 1). Each file must contain at least one sample.

| File | Playback |
| --- | --- |
| `call_start.wav` | Once when a call starts connecting |
| `call_ring.wav` | Loops after the start cue until connected. Include the pause between rings in the loop. |
| `call_ready.wav` | Once when the call connects |
| `call_end.wav` | Once when the call ends, fails or is cancelled |

Releases include all four cues. Bestie skips an unavailable cue so a missing
or damaged file cannot block a call.
