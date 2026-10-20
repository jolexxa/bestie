Here's what I ran into today. I pasted the function straight from the editor without a fence, so this is how it lands in the composer:

final class WordRules {
  const WordRules(this.jump);

  final WordJump jump;

  static bool isWordCharacter(String grapheme) =>
      _wordCharacter.hasMatch(grapheme);
}

And then the commands I used to reproduce it, also unfenced:

$ dart pub get
$ dart test test/src/core/word_rules_test.dart
$ dart run melos run analyze --no-select

The config that was loaded at the time, pasted from the JSON file:

{
  "provider": "local",
  "model": "qwen3-8b",
  "models": {
    "paths": ["~/.bestie/models"]
  }
}

Here is the same thing with a proper fence, which should colour the same way but through the markdown path rather than the detector:

```dart
OpResult transpose(EditorDocument document) {
  final head = document.selection.main.head;
  return _replace(document, head - 1, head + 1, swapped);
}
```

So the question is whether the three unfenced blocks lock to their language within a few lines and never flip once locked, while this prose around them stays plain.
