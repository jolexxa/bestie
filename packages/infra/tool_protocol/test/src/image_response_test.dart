import 'dart:typed_data';

import 'package:prompt_content_protocol/prompt_content_protocol.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  test('only accepted snapshots provide a durable reference', () {
    const ref = ImageRef(digest: 'a', mediaType: 'image/jpeg', byteCount: 3);
    expect(const ImageSaved(ref).reference, ref);
    expect(const ImageSaveFailed('full').message, 'full');
    expect(const ImageRequestExpired(), isNot(isA<SaveImageResult>()));
  });

  test('legacy tool answers have no images', () {
    final response =
        ToolCallResponseMapper.fromMap({
              'type': 'ok',
              'toolName': 'search',
              'callId': '1',
              'content': 'done',
            })
            as ToolCallSucceeded;
    expect(response.images, isEmpty);
  });

  test('ordered references are immutable through settlement and replay', () {
    const ref = ImageRef(digest: 'a', mediaType: 'image/jpeg', byteCount: 3);
    const second = ImageRef(digest: 'b', mediaType: 'image/png', byteCount: 8);
    final images = [ref, second, ref];
    final response = ToolCallSucceeded.withImages(
      callId: '1',
      toolName: 'view_image',
      content: 'read',
      images: images,
    );
    images.clear();
    final restored =
        ToolCallResponseMapper.fromJson(response.toJson()) as ToolCallSucceeded;
    for (final answer in [response, restored]) {
      expect(answer.images, [ref, second, ref]);
      expect(answer.images.clear, throwsUnsupportedError);
      expect(answer.modelText, 'read');
    }
  });

  test('foreground jobs carry bytes separately from text', () {
    final image = PromptImage(Uint8List.fromList([1, 2]));
    final job = ImageJobSucceeded('read', image);
    expect(job.image, same(image));
    expect(job.contribution, isNull);
  });
}
