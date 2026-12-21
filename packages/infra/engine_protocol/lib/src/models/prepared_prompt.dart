import 'package:engine_protocol/src/context/context.dart';
import 'package:engine_protocol/src/models/prompt_part.dart';
import 'package:engine_protocol/src/runtime/tokenized_string.dart';

/// Only vocabulary tokens enter the sampler. Row offsets also include
/// the interleaved embeddings, which must end before the final text token.
final class PreparedPrompt {
  const PreparedPrompt(this.tokens, this.embeddings);
  final TokenizedString tokens;
  final List<EmbeddingSpan> embeddings;

  int get length =>
      embeddings.fold(tokens.length, (n, e) => n + e.extent.tokenCount);

  bool get valid {
    var end = 0;
    for (final span in embeddings) {
      if (span.start < end ||
          span.extent.tokenCount <= 0 ||
          span.extent.positionCount <= 0) {
        return false;
      }
      end = span.end;
    }
    return end < length;
  }

  int textOffset(int boundary) {
    var offset = boundary;
    for (final span in embeddings) {
      if (span.end > boundary) break;
      offset -= span.extent.tokenCount;
    }
    return offset;
  }

  int positionAt(int boundary) {
    var cursor = boundary;
    for (final span in embeddings) {
      if (span.end > boundary) break;
      cursor += span.extent.positionCount - span.extent.tokenCount;
    }
    return cursor;
  }

  /// The temporal position of an embedding can repeat across all its rows.
  int minimumCeiling(int boundary) {
    for (final span in embeddings) {
      if (span.end == boundary) return positionAt(span.start);
    }
    return positionAt(boundary) - 1;
  }

  TokenizedString samplerPrefix(int boundary) =>
      tokens.sublist(0, textOffset(boundary));

  int commonPrefix(PreparedPrompt other) {
    var row = 0;
    var text = 0;
    var index = 0;
    final limit = length < other.length ? length : other.length;
    while (row < limit) {
      final left = index < embeddings.length ? embeddings[index] : null;
      final right = index < other.embeddings.length
          ? other.embeddings[index]
          : null;
      if (left?.start == row || right?.start == row) {
        if (left == null || right == null || !left.matches(right)) break;
        row = left.end;
        index++;
      } else {
        if (tokens[text] != other.tokens[text]) break;
        row++;
        text++;
      }
    }
    return row;
  }
}

abstract interface class PromptPreparer {
  PreparePromptResult prepare(List<PromptPart> parts, {required bool addBos});
}

sealed class PreparePromptResult {
  const PreparePromptResult();
}

final class PromptPrepared extends PreparePromptResult {
  const PromptPrepared(this.prompt, {this.resources});
  final PreparedPrompt prompt;
  final PreparedEmbeddings? resources;
}

final class PromptPreparationFailed extends PreparePromptResult {
  const PromptPreparationFailed(this.message, {this.image});
  final ImageRejection? image;
  final String message;
}

/// Preparing a span may run independently of the sequence and its KV cache.
abstract interface class BackgroundEmbeddings implements PreparedEmbeddings {
  bool needsEncoding(EmbeddingSpan span);
  Future<EncodingResult> encode(EmbeddingSpan span);
}

sealed class EncodingResult {
  const EncodingResult();
}

final class EncodingSucceeded extends EncodingResult {
  const EncodingSucceeded();
}

final class EncodingFailed extends EncodingResult {
  const EncodingFailed(this.message);
  final String message;
}
