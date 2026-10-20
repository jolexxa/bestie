# Benchmark baseline

JIT on the machine that last ran `dart run benchmark/main.dart --update`; budgets are for AOT.

| Case | Budget | Mean |
| --- | --- | --- |
| Open prose.md, first layout at 80 columns | 16.000 ms | 0.404 ms |
| Keystroke at the end of prose.md | 1.000 ms | 0.003 ms |
| Keystroke in the middle of a 10k-line document | 1.000 ms | 0.860 ms |
| Paste 50k characters | 50.000 ms | 8.182 ms |
| Resize 80 to 40 columns on prose.md | 16.000 ms | 0.800 ms |
| Scroll one page, 10k-line document | 1.000 ms | 0.002 ms |
| Apply then undo 100 groups of history | 100.000 ms | 4.575 ms |
| Keystroke in prose.md with a hundred chips | 1.000 ms | 0.011 ms |
| Tokenize prose.md with twenty @ tokens added | 1.000 ms | 0.010 ms |
| Highlight 213 KB document, full | 16.000 ms | 8.375 ms |
| Highlight after a mid-file keystroke | 1.000 ms | 0.633 ms |
| Map 1,000 anchors through a change set | 1.000 ms | 0.178 ms |
