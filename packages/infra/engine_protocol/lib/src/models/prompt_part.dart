import 'dart:typed_data';

/// One ordered input to the prompt tokenizer.
sealed class PromptPart {
  const PromptPart();
}

final class PromptText extends PromptPart {
  const PromptText(this.text);
  final String text;
}

/// A snapshot of encoded image bytes, independent of the original source.
final class PromptImage extends PromptPart {
  PromptImage(Uint8List bytes)
    : bytes = Uint8List.fromList(bytes).asUnmodifiableView();
  final Uint8List bytes;
}

/// Turn-owned inputs borrowed only while materializing an embedding.
abstract interface class PreparedEmbeddings {
  void dispose();
}
