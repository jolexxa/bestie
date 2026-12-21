import 'dart:typed_data';

import 'package:engine_protocol/engine_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('images own a read-only snapshot', () {
    final source = Uint8List.fromList([1, 2, 3]);
    final image = PromptImage(source);
    source[0] = 9;
    expect(image.bytes, [1, 2, 3]);
    expect(() => image.bytes[0] = 42, throwsUnsupportedError);
  });
  test('text keeps literal markers', () {
    expect(const PromptText('<image>').text, '<image>');
  });
}
