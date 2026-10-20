# Benchmark baseline

JIT on the machine that last ran `dart run benchmark/main.dart --update`; budgets are for AOT.

| Case | Budget | Mean |
| --- | --- | --- |
| Open prose.md, first layout at 80 columns | 16.000 ms | 0.360 ms |
| Keystroke at the end of prose.md | 1.000 ms | 0.002 ms |
| Keystroke in the middle of a 10k-line document | 1.000 ms | 0.256 ms |
| Paste 50k characters | 50.000 ms | 7.359 ms |
| Resize 80 to 40 columns on prose.md | 16.000 ms | 0.719 ms |
| Scroll one page, 10k-line document | 1.000 ms | 0.001 ms |
| Apply then undo 100 groups of history | 100.000 ms | 4.436 ms |
| Tokenize prose.md with twenty @ tokens added | 1.000 ms | 0.010 ms |
| Highlight 213 KB document, full | 16.000 ms | 8.305 ms |
| Highlight after a mid-file keystroke | 1.000 ms | 0.619 ms |
| Detect language of an unfenced paste | 10.000 ms | 0.324 ms |
| Map 1,000 anchors through a change set | 1.000 ms | 0.175 ms |
