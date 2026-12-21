import 'dart:typed_data';

import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';

void main() {
  final png = PromptImage(
    Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
  );
  test('round trips image parts within a single prompt budget', () {
    final sender = ImageContentCodec();
    final receiver = ImageContentCodec();
    for (var i = 0; i < 8; i++) {
      final sent = sender.encode(png) as ImagePartAccepted<Map<String, String>>;
      expect(sent.value['media_type'], 'image/png');
      expect(
        (receiver.decode(sent.value) as ImagePartAccepted<PromptImage>)
            .value
            .bytes,
        png.bytes,
      );
    }
    expect(sender.encode(png), isA<ImagePartRejected<Object>>());
  });
  test('rejects unsafe or malformed bytes', () {
    expect(
      ImageContentCodec().encode(PromptImage(Uint8List(1))),
      isA<ImagePartRejected<Object>>(),
    );
    for (final data in ['====', '/9j_', '/9j/', '%FFD', '/9j=', 'abc']) {
      expect(
        ImageContentCodec().decode({
          'type': 'bestie_image',
          'media_type': 'image/png',
          'data': data,
        }),
        isA<ImagePartRejected<Object>>(),
      );
    }
  });
}
