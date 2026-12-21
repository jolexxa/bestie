import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:local_server_protocol/src/models/model_index.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';

const bestieImageHeader = 'X-Bestie-Image-Load';
const int maxChatBodyBytes = 32 * 1024 * 1024;

extension ImageLoadTag on LocalLoadIdentity {
  String get imageLoadTag => sha256.convert(utf8.encode(toJson())).toString();
}

sealed class ImagePartResult<T> {
  const ImagePartResult();
}

final class ImagePartAccepted<T> extends ImagePartResult<T> {
  const ImagePartAccepted(this.value);
  final T value;
}

final class ImagePartRejected<T> extends ImagePartResult<T> {
  const ImagePartRejected(this.reason);
  final String reason;
}

/// One codec per prompt, counting images across all message roles.
final class ImageContentCodec {
  static const type = 'bestie_image';
  static const _invalid =
      'Expected a base64 PNG or JPEG matching its media type.';
  final _budget = PromptImageBudget();

  ImagePartResult<Map<String, String>> encode(PromptImage image) {
    final bytes = image.bytes;
    if (!_budget.reserveBytes(bytes.length)) {
      return const ImagePartRejected(PromptImageBudget.exceeded);
    }
    final format = PromptImageFormat.detect(bytes);
    if (format == null) return const ImagePartRejected(_invalid);
    return ImagePartAccepted({
      'type': type,
      'media_type': format.mediaType,
      'data': base64Encode(bytes),
    });
  }

  ImagePartResult<PromptImage> decode(Map<String, Object?> part) {
    final data = part['data'];
    final media = part['media_type'];
    if (part.length != 3 ||
        part['type'] != type ||
        data is! String ||
        data.isEmpty ||
        data.length % 4 != 0 ||
        !PromptImageFormat.values.any((f) => f.mediaType == media)) {
      return const ImagePartRejected(_invalid);
    }
    final padding = data.endsWith('==')
        ? 2
        : data.endsWith('=')
        ? 1
        : 0;
    final length = data.length ~/ 4 * 3 - padding;
    if (!_budget.reserveBytes(length)) {
      return const ImagePartRejected(PromptImageBudget.exceeded);
    }
    for (var i = 0; i < data.length - padding; i++) {
      final c = data.codeUnitAt(i);
      if (!(c >= 65 && c <= 90 ||
          c >= 97 && c <= 122 ||
          c >= 48 && c <= 57 ||
          c == 43 ||
          c == 47)) {
        return const ImagePartRejected(_invalid);
      }
    }
    try {
      final bytes = base64Decode(data);
      if (bytes.length != length ||
          PromptImageFormat.detect(bytes)?.mediaType != media) {
        return const ImagePartRejected(_invalid);
      }
      return ImagePartAccepted(PromptImage(bytes));
    } on FormatException {
      return const ImagePartRejected(_invalid);
    }
  }
}
