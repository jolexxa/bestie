#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// The owning isolate serializes calls. All input strings are borrowed UTF-8.
void* ptts_adapter_open(const char* model, const char* voice, char* error, size_t capacity);
int32_t ptts_adapter_rate(const void* state);
// Speed scales the speaking tempo from 0.75 to 2.5 without changing pitch.
bool ptts_adapter_speak_at_speed(const void* state, const char* text, const char* voice, float speed);
void ptts_adapter_cancel(const void* state);
// 0 waiting, -1 sentence complete, -2 error. Provide at least 1024 samples.
int32_t ptts_adapter_read(void* state, float* output, size_t capacity);
const char* ptts_adapter_message(const void* state);
void ptts_adapter_close(void* state);
