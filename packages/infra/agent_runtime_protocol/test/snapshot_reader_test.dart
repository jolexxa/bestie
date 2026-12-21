import 'dart:typed_data';

import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('read results distinguish a verified image from missing history', () {
    final image = PromptImage(Uint8List(1));
    expect(ImageRead(image).image, same(image));
    expect(const ImageUnavailable(), isNot(isA<ImageRead>()));
  });
}
