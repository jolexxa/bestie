# Benchmark baseline

JIT on the machine that last ran `dart run benchmark/main.dart --update`; budgets are for AOT.

| Case | Budget | Mean |
| --- | --- | --- |
| Detect language of an unfenced paste | 10.000 ms | 0.434 ms |
| Scan a streamed fence up to its lock, chunk by chunk | 10.000 ms | 0.432 ms |
| Scan a chunk of a locked fence, remembered | 1.000 ms | 0.000 ms |
| Scan sixty lines of prose that never lock | 16.000 ms | 11.270 ms |
