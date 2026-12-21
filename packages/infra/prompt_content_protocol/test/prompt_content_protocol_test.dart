import 'dart:typed_data';

import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('each rejection distinguishes the occurrence and cause', () {
    const first = ImageRejection(0, ImageRejectionKind.invalid);
    expect({
      first,
      const ImageRejection(1, ImageRejectionKind.invalid),
      const ImageRejection(0, ImageRejectionKind.budget),
    }, hasLength(3));
    expect(first, const ImageRejection(1 - 1, ImageRejectionKind.invalid));
    expect(
      first == const ImageRejection(1, ImageRejectionKind.invalid),
      isFalse,
    );
  });
  test('snapshots encoded bytes and detects only PNG or JPEG', () {
    final source = Uint8List.fromList([255, 216, 255]);
    final image = PromptImage(source);
    source[0] = 0;
    expect(() => image.bytes[0] = 0, throwsUnsupportedError);
    expect(PromptImageFormat.detect(image.bytes)?.mediaType, 'image/jpeg');
    expect(PromptImageFormat.detect(source), isNull);
    expect(
      PromptImageFormat.detect(
        Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      )?.mediaType,
      'image/png',
    );
    expect(const PromptText('hello').text, 'hello');
  });
  test('charges repeated files against count and bytes', () {
    final budget = PromptImageBudget();
    expect(budget.reserveBytes(0), isFalse);
    for (var i = 0; i < 8; i++) {
      expect(budget.reserveBytes(1), isTrue);
    }
    expect(budget.reserveBytes(1), isFalse);
    final other = PromptImageBudget();
    expect(other.reserveBytes(16 * 1024 * 1024), isTrue);
    expect(other.reserveBytes(1), isFalse);
  });
  test('bounds the longest edge and combined pixels', () {
    final budget = PromptImageBudget();
    expect(budget.reservePixels(8193, 1), isFalse);
    expect(budget.reservePixels(1, 8193), isFalse);
    expect(budget.reservePixels(0, 1), isFalse);
    expect(budget.reservePixels(1, 0), isFalse);
    expect(budget.reservePixels(8192, 1024), isTrue);
    expect(budget.reservePixels(1024, 8192), isTrue);
    expect(budget.reservePixels(1, 1), isFalse);
  });
}
