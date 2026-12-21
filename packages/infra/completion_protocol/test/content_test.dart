import 'dart:typed_data';

import 'package:completion_protocol/completion_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('preserves ordered image parts without a lossy text fallback', () {
    final image = PromptImage(Uint8List(3));
    final parts = [const PromptText('a'), image, const PromptText('b')];
    final user = CompletionUserMessage.parts(parts);
    final tool = CompletionToolResultMessage.parts(
      toolCallId: 'c',
      name: 'view_image',
      parts: parts,
    );
    parts.clear();
    expect(user.parts, [const PromptText('a'), image, const PromptText('b')]);
    expect(tool.parts, user.parts);
    expect(
      CompletionRequest(model: 'model', messages: [user]).hasImages,
      isTrue,
    );
    expect(
      CompletionRequest(model: 'model', messages: [tool]).hasImages,
      isTrue,
    );
    expect(tool.hasImages, isTrue);
    expect(() => user.text, throwsUnsupportedError);
    expect(() => tool.content, throwsUnsupportedError);
    expect(CompletionUserMessage.parts(const [PromptText('a')]).text, 'a');
    expect(
      (const CompletionUserMessage('a').parts.single as PromptText).text,
      'a',
    );
  });
}
