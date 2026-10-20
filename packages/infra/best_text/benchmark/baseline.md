# Benchmark baseline

JIT on the machine that last ran `dart run benchmark/main.dart --update`; budgets are for AOT.

| Case | Budget | Mean |
| --- | --- | --- |
| Open prose.md, first layout at 80 columns | 16.000 ms | 0.361 ms |
| Keystroke at the end of prose.md | 1.000 ms | 0.002 ms |
| Keystroke in the middle of a 10k-line document | 1.000 ms | 0.257 ms |
| Paste 50k characters | 50.000 ms | 7.411 ms |
| Resize 80 to 40 columns on prose.md | 16.000 ms | 0.721 ms |
| Scroll one page, 10k-line document | 1.000 ms | 0.001 ms |
| Apply then undo 100 groups of history | 100.000 ms | 4.443 ms |
| Map 1,000 anchors through a change set | 1.000 ms | 0.175 ms |
