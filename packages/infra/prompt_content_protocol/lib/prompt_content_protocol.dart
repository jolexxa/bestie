import 'dart:typed_data';

import 'package:meta/meta.dart';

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

enum PromptImageFormat {
  png('image/png'),
  jpeg('image/jpeg');

  const PromptImageFormat(this.mediaType);
  final String mediaType;

  static PromptImageFormat? detect(Uint8List bytes) => switch (bytes) {
    [0xff, 0xd8, 0xff, ...] => jpeg,
    [137, 80, 78, 71, 13, 10, 26, 10, ...] => png,
    _ => null,
  };
}

/// Counts every occurrence, even a repeated image, across one prompt.
final class PromptImageBudget {
  static const maxImages = 8;
  static const int maxBytes = 16 * 1024 * 1024;
  static const int maxPixels = 16 * 1024 * 1024;
  static const maxSide = 8192;
  static const exceeded = 'At most eight images and 16 MiB per prompt.';

  int _count = 0;
  int _bytes = 0;
  int _pixels = 0;

  bool canReserveBytes(int length) =>
      length > 0 && length <= maxBytes - _bytes && _count < maxImages;
  bool reserveBytes(int length) {
    if (!canReserveBytes(length)) return false;
    _count++;
    _bytes += length;
    return true;
  }

  bool reservePixels(int width, int height) {
    if (width < 1 ||
        width > maxSide ||
        height < 1 ||
        height > maxSide ||
        width * height > maxPixels - _pixels) {
      return false;
    }
    _pixels += width * height;
    return true;
  }
}

enum ImageStage { queued, encoding }

enum ImageRejectionKind { invalid, budget }

/// Zero-based occurrence in the submitted image order.
@immutable
final class ImageRejection {
  const ImageRejection(this.index, this.kind);

  final int index;
  final ImageRejectionKind kind;

  @override
  bool operator ==(Object other) =>
      other is ImageRejection && index == other.index && kind == other.kind;
  @override
  int get hashCode => Object.hash(index, kind);
}
