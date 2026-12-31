#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// On failure, returns NULL and writes a terminated error if capacity permits.
void* nemo_adapter_open_recognizer(const char* asr, char* error, size_t capacity);
bool nemo_adapter_feed(const void* state, const float* input, size_t count);
void nemo_adapter_reset(const void* state);
// 0 empty, 1 partial, 2 final, -1 error. Copy the text before polling again.
int32_t nemo_adapter_next(void* state);
const char* nemo_adapter_message(const void* state);
void nemo_adapter_close(void* state);
size_t nemo_adapter_pending(const void* state);
