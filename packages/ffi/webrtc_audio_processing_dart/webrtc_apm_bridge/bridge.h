#pragma once

typedef struct BestieApm BestieApm;
BestieApm *bestie_apm_create(void);
int bestie_apm_reset(BestieApm *apm);
/* Borrow 480 mono f32 samples per plane. Replace capture on success. */
int bestie_apm_process(BestieApm *apm, const float *render, float *capture,
                       int delay_ms);
float bestie_apm_voice_probability(const BestieApm *apm);
void bestie_apm_destroy(BestieApm *apm);
