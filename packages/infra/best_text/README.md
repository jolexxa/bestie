# best_text

The text editor behind bestie's composer, palette and config fields: a
nocterm component over an `EditorController`, with undo per actor, chips,
syntax highlighting, paste detection, mouse selection and an authority that
lets an AI peer edit the same text while the user types.

Layers, each importing only the ones before it: `core` (text, change sets,
history) → `intent` (keymap, gestures) → `decorations` (tokens, chips,
highlighting, detection) → `display` (wrapping, cells) → `collab`
(authority, peers, remote cursors) → `view` (the component and renderer).
Only `view` and the keymap touch nocterm.

## Playing with it

```bash
dart run e2e/app.dart --open fixtures/prose_with_code.md \
  --grammar markdown --detect --resolve --indent
```

- `--grammar <name>` highlights the whole text with a val_highlight grammar;
  fences inside markdown embed their info-string language.
- `--detect` guesses the language of pasted code and colours it as its own
  island; `pl_detection/fixtures/detect/` has a snippet per language.
- `--resolve` turns `@` and `/` into chips with a suggestion popup.
- `--indent` makes Tab and Shift+Tab indent, and Enter keep the indentation.
- `--ai` streams text from a fake AI peer while you type.
- `--lines N` caps the height so you can watch it scroll.

`e2e/driver.dart` runs the same app under a PTY from the shell or from a
scenario file under `e2e/scenarios/`, which the test suite replays.

## Keys

| Keys | Does |
|---|---|
| Enter | submits |
| Shift+Enter, Alt+Enter, Ctrl+Enter, Ctrl+J | newline |
| arrows, Home, End, PageUp, PageDown | move; Shift extends the selection |
| Ctrl/Alt + ←/→, Alt+B / Alt+F | by word; Shift extends |
| Ctrl + Home/End | document start/end |
| Ctrl/Alt + Backspace/Delete, Alt+D | delete a word |
| Ctrl+A, Ctrl+X, Ctrl+T | select all, cut, transpose |
| Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z | undo, redo (your own edits only) |
| Tab, Shift+Tab | indent and outdent when an indent policy is on |
| Esc, ↑/↓, Tab, Enter | drive the suggestion popup while it is open |
| click, double, triple, drag, Shift+click | select by grapheme, word, line |

Ctrl+C and Tab fall through to the host so it can quit or move focus.

## What terminals deliver

The editor only sees the bytes a terminal sends. Terminals that speak the
kitty keyboard protocol (kitty, Ghostty, WezTerm, foot, iTerm2, Alacritty)
report every modifier, so everything above works. Legacy terminals cannot
distinguish Shift+Enter or Ctrl+Enter from Enter, so there the newline key
is Ctrl+J, or Alt+Enter where Alt is sent as an escape prefix.

| Terminal | Shift+←/→ | Shift+↑/↓ | word keys | newline | verified |
|---|---|---|---|---|---|
| kitty protocol terminals | yes | yes | yes | any of the four | by design, not yet on a real terminal |
| macOS Terminal.app | yes | **no**, the app keeps Shift+↑/↓ for its own screen selection | Alt+←/→ arrive as Alt+B/F and Ctrl+arrows as themselves, but Shift is dropped from both, so word jumps work and word selection needs the mouse | Ctrl+J, or Alt+Enter with "Use Option as Meta Key" | yes |
| Zed terminal | yes | yes | yes | Ctrl+J | yes |
| Windows Terminal | yes | yes | yes | Ctrl+J, Alt+Enter | not yet |
| GNOME Terminal, Konsole | yes | yes | yes | Ctrl+J, Alt+Enter | not yet |

Ctrl+J relies on nocterm putting stdin in true raw mode, which it does by
clearing the line discipline's ICRNL flag; without that the kernel turns
Enter's CR into the same LF byte Ctrl+J sends.

To see what a terminal sends for a key, run `cat -v`, press the key and read
the escape; `^[[1;2B` is Shift+↓, `^[[B` means the Shift was dropped.
