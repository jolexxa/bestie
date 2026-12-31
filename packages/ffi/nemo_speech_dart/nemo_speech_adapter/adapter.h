#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// Pass -1 to use the default synthesis seed.
void* nemo_adapter_open(const char* asr, const char* tts, const char* codec, const char* tokenizer, char* error, size_t capacity, int32_t seed);
int32_t nemo_adapter_rate(const void* state);
bool nemo_adapter_feed(const void* state, const float* input, size_t count);
void nemo_adapter_reset(const void* state);
// 0 empty, 1 partial, 2 final, -1 error. Copy the text before polling again.
int32_t nemo_adapter_next(void* state);
const char* nemo_adapter_message(const void* state);
bool nemo_adapter_speak(const void* state, const char* text);
void nemo_adapter_cancel(const void* state);
// Up to 1024 floats, 0 empty, -1 complete, -2 error.
int32_t nemo_adapter_read(void* state, float* output, size_t capacity);
void nemo_adapter_close(void* state);
size_t nemo_adapter_pending(const void* state);
