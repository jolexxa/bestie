#pragma once
#include <stdint.h>
#include <stdbool.h>
typedef struct bestie_ma_levels {
    uint64_t position;
    uint64_t timestamp_ns;
    uint64_t lost_frames;
    uint64_t silence_frames;
    uint32_t queued;
    uint32_t delay_ms;
} bestie_ma_levels;

// Create has no device side effects. Start explicitly requests the microphone.
void* bestie_ma_create(bool muted);
bool bestie_ma_microphone_blocked(void);
int32_t bestie_ma_start(void* handle);
// Borrowed until close. NULL when no name is available.
const char* bestie_ma_input_name(const void* handle);
const char* bestie_ma_output_name(const void* handle);
bool bestie_ma_status(const void* handle, bestie_ma_levels* levels);
void bestie_ma_close(void* handle);
void bestie_ma_mute(const void* handle, bool muted);
void bestie_ma_flush(const void* handle);
void bestie_ma_discard_capture(const void* handle);
bool bestie_ma_process(const void* handle, const float* input, float* output, uint32_t frames);
bool bestie_ma_read(const void* handle, float* capture, float* reference, uint32_t frames);
uint32_t bestie_ma_write(const void* handle, const float* pcm, uint32_t frames);
void* bestie_ma_resampler(uint32_t rate);
int32_t bestie_ma_convert(void* converter, const float* input, uint32_t frames, float* output, uint32_t capacity);
void bestie_ma_free_resampler(void* converter);
